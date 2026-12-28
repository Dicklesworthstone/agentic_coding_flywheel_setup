import { readFile, writeFile } from "node:fs/promises";
import { expect, type Page, test } from "@playwright/test";

/**
 * Standard timeouts for different scenarios.
 * Using longer timeouts prevents flaky tests on slow networks/CI environments.
 */
const TIMEOUTS = {
  /** Page hydration and content loading - generous for slow networks */
  PAGE_LOAD: 10000,
  /** Loading spinner should resolve within this time - critical for UX */
  LOADING_SPINNER: 8000,
  /** Form validation state updates */
  VALIDATION: 10000,
  /** Navigation and redirects */
  NAVIGATION: 5000,
  /** Quick checks that should be fast */
  FAST: 3000,
} as const;

const COMPLETED_STEPS_KEY = "agent-flywheel-wizard-completed-steps";
const COMMAND_COMPLETION_PREFIX = "acfs-command-";
const ACFS_REF_KEY = "agent-flywheel-acfs-ref";
const VPS_READINESS_SELECTION_KEY = "agent-flywheel-vps-readiness-selection";
const FINAL_STEP_PREREQUISITES = Array.from({ length: 12 }, (_, index) => index + 1);

// Selector convention: the mobile dock mirrors the page's primary button
// label ("Continue to SSH" appears twice on phones), so page-button selectors
// are scoped to the <main> landmark (`main button:has-text(...)` /
// `page.getByRole("main").getByRole("button", ...)`); the dock is reached only
// through `wizard-dock-next` / clickWizardForward().
/**
 * Press the wizard's forward control. The mobile dock's forward button
 * mirrors the page's own primary button and hides while that button is on
 * screen, so whichever of the two is currently visible is the one to press.
 */
async function clickWizardForward(page: Page): Promise<void> {
  const dockNext = page.getByTestId("wizard-dock-next");
  if (await dockNext.isVisible()) {
    await dockNext.click();
    return;
  }
  await page.locator("[data-wizard-primary-cta]").first().click();
}

/**
 * Select an OS card and wait until the selection is reflected
 * (`aria-checked="true"`), re-clicking if the first press landed while the
 * step was still mounting after a client-side navigation.
 */
async function selectOS(page: Page, name: RegExp): Promise<void> {
  const radio = page.getByRole("radio", { name });
  for (let attempt = 0; attempt < 3; attempt += 1) {
    await radio.click();
    try {
      await expect(radio).toHaveAttribute("aria-checked", "true", { timeout: 2000 });
      return;
    } catch {
      // retry
    }
  }
  await expect(radio).toHaveAttribute("aria-checked", "true");
}

/**
 * Step 9 only unlocks "Installation finished" once the installer card's
 * "I ran this command" checkbox is ticked (it gates like the doctor step).
 */
async function acknowledgeInstallerCommand(page: Page): Promise<void> {
  // Same control lib/wizardSteps.ts focuses: the key is bound to the exact command.
  const box = page.locator('[data-acfs-completion-key^="run-flywheel-installer-v2-"]');
  await box.scrollIntoViewIfNeeded();
  if ((await box.getAttribute("data-state")) !== "checked") {
    await box.click();
  }
  await expect(box).toHaveAttribute("data-state", "checked");
}

/**
 * Step 13 unlocks only for a doctor acknowledgement bound to this exact
 * installation (c12e1784): status-check derives a flywheel-doctor-v2-<sha256>
 * key from the install command, host and catalogue digests, so a seeded legacy
 * "flywheel-doctor" flag no longer counts. Tick the real control instead of
 * forging a storage key.
 */
async function acknowledgeDoctorRun(page: Page, { stay = false } = {}): Promise<void> {
  // `stay` acknowledges on the current Status Check URL, keeping any query overlay.
  if (!stay) await page.goto("/wizard/status-check");
  const box = page.locator("#flywheel-doctor");
  await expect(box).toBeEnabled({ timeout: TIMEOUTS.PAGE_LOAD });
  if ((await box.getAttribute("data-state")) !== "checked") {
    await box.click();
  }
  await expect(box).toHaveAttribute("data-state", "checked");
}

function urlPathWithOptionalQuery(pathname: string): RegExp {
  const escaped = pathname.replace(/[.*+?^${}()|[\]\\]/g, "\\$&");
  return new RegExp(`${escaped}(\\?.*)?$`);
}

/**
 * Helper to set up prerequisite state for later wizard steps.
 * This avoids repeating the same setup code in every test.
 */
async function setupWizardState(
  page: Page,
  options: {
    os?: "mac" | "windows";
    ip?: string;
    acfsRef?: string;
    completedSteps?: number[];
    commandCompletions?: string[];
  } = {},
) {
  await page.goto("/");
  await page.evaluate(
    ({
      os,
      ip,
      acfsRef,
      completedSteps,
      commandCompletions,
      completedStepsKey,
      commandCompletionPrefix,
      acfsRefKey,
    }) => {
      localStorage.clear();
      if (os) localStorage.setItem("agent-flywheel-user-os", os);
      if (ip) localStorage.setItem("agent-flywheel-vps-ip", ip);
      if (acfsRef) localStorage.setItem(acfsRefKey, acfsRef);

      // If completedSteps is not provided, default to completing all steps up to 13
      // so the layout doesn't automatically redirect us to step 1 during tests.
      const steps = completedSteps || Array.from({ length: 13 }, (_, i) => i + 1);
      localStorage.setItem(completedStepsKey, JSON.stringify(steps));

      if (commandCompletions) {
        for (const key of commandCompletions) {
          localStorage.setItem(`${commandCompletionPrefix}${key}`, "true");
        }
      }
    },
    {
      os: options.os,
      ip: options.ip,
      acfsRef: options.acfsRef,
      completedSteps: options.completedSteps,
      commandCompletions: options.commandCompletions,
      completedStepsKey: COMPLETED_STEPS_KEY,
      commandCompletionPrefix: COMMAND_COMPLETION_PREFIX,
      acfsRefKey: ACFS_REF_KEY,
    },
  );
}

// The create-vps checklist renders on the client after it reads storage, so a bare
// count() right after navigation can see zero boxes and silently tick nothing.
const CREATE_VPS_CHECKLIST_SIZE = 4;

function createVpsCheckboxes(page: Page) {
  return page.locator('button[role="checkbox"]');
}

async function checkAllCreateVpsItems(page: Page) {
  const checkboxes = createVpsCheckboxes(page);
  await expect(checkboxes).toHaveCount(CREATE_VPS_CHECKLIST_SIZE);
  for (let i = 0; i < CREATE_VPS_CHECKLIST_SIZE; i++) {
    await checkboxes.nth(i).click();
    await expect(checkboxes.nth(i)).toHaveAttribute("aria-checked", "true");
  }
}

/**
 * Agent Flywheel Wizard Flow E2E Tests
 *
 * These tests verify the complete wizard user journey works correctly,
 * including state persistence, navigation, and edge cases.
 *
 * Button text for each step:
 * - Step 1 (OS Selection): "Continue"
 * - Step 2 (Install Terminal): "I installed it, continue"
 * - Step 3 (Generate SSH Key): "I saved my public key"
 * - Step 4 (Rent VPS): "I rented a VPS"
 * - Step 5 (Create VPS): "Continue to SSH"
 * - Step 6 (SSH Connect): "I'm connected, continue"
 * - Step 7 (Accounts): "Continue"
 * - Step 8 (Pre-Flight Check): "Continue" (after checking "Pre-flight passed")
 * - Step 9 (Run Installer): "Installation finished"
 * - Step 10 (Reconnect Ubuntu): "I'm connected as ubuntu"
 * - Step 11 (Verify Key Connection): "My key works, continue"
 * - Step 12 (Status Check): "Everything looks good!"
 * - Step 13 (Launch Onboarding): "Start Learning Hub"
 */

test.describe("Wizard Flow", () => {
  test.beforeEach(async ({ context }) => {
    // Clear state via browser context rather than double-navigating
    await context.clearCookies();
  });

  test("should navigate from home to wizard", async ({ page }) => {
    // Clear localStorage by adding an init script for the very first load,
    // or just clear it after goto.
    await page.goto("/");
    await page.evaluate(() => localStorage.clear());
    // Reload to ensure state is clean
    await page.reload();
    await page.waitForLoadState("networkidle");

    // Click the primary CTA
    await page.getByRole("link", { name: /start the wizard/i }).click();

    // Should be on step 1 (OS selection)
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/os-selection"));
    await expect(page.locator("h1").first()).toBeVisible();
    await expect(page.getByRole("heading", { level: 1 }).first()).toContainText(
      /OS|operating|computer/i,
    );
  });

  test("should complete step 1: OS selection", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.evaluate(() => localStorage.clear());
    await page.reload();
    await page.waitForLoadState("networkidle");

    // Page should load without getting stuck
    await expect(page.locator("h1").first()).toBeVisible({ timeout: 10000 });

    // Select macOS
    await page.getByRole("radio", { name: /Mac/i }).click();

    // Wait for Continue button to be visible and clickable
    const continueBtn = page.getByRole("main").getByRole("button", { name: /continue/i });
    await expect(continueBtn).toBeVisible();
    await continueBtn.click();

    // Should navigate to step 2
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));
    expect(new URL(page.url()).searchParams.get("os")).toBe("mac");
  });

  test("should complete step 2: Install terminal", async ({ page }) => {
    // Set up prerequisite state
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();

    // Now on step 2
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));
    await page.waitForLoadState("domcontentloaded");
    await expect(page.locator("h1").first()).toContainText(/terminal/i);

    // Click continue
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();

    // Should navigate to step 3
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/generate-ssh-key"));
    expect(new URL(page.url()).searchParams.get("os")).toBe("mac");
  });

  test("should complete step 3: Generate SSH key", async ({ page }) => {
    // Set up prerequisite state
    await page.goto("/wizard/os-selection");
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();

    // Now on step 3
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/generate-ssh-key"));
    await expect(page.locator("h1").first()).toContainText(/SSH/i);

    // Click the step 3 specific button
    await page.click('main button:has-text("I saved my public key")');

    // Should navigate to step 4
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/rent-vps"));
    expect(new URL(page.url()).searchParams.get("os")).toBe("mac");
  });

  test("should use idempotent SSH key commands on Mac and Windows", async ({ page }) => {
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2] });
    await page.goto("/wizard/generate-ssh-key");
    await page.waitForLoadState("domcontentloaded");

    await expect(page.getByText(/safe to rerun/i)).toBeVisible();
    await expect(page.getByText(/No prompts expected/i)).toBeVisible();
    await expect(
      page
        .locator("code")
        .filter({
          hasText: "ssh-keygen -y -f ~/.ssh/acfs_ed25519",
        })
        .first(),
    ).toBeVisible();
    await expect(
      page
        .locator("code")
        .filter({
          hasText: 'ssh-keygen -t ed25519 -C "acfs" -f ~/.ssh/acfs_ed25519 -N ""',
        })
        .first(),
    ).toBeVisible();

    await setupWizardState(page, { os: "windows", completedSteps: [1, 2] });
    await page.goto("/wizard/generate-ssh-key");
    await page.waitForLoadState("domcontentloaded");

    await expect(
      page
        .locator("code")
        .filter({
          hasText: "Test-Path $HOME\\.ssh\\acfs_ed25519",
        })
        .first(),
    ).toBeVisible();
    await expect(
      page
        .locator("code")
        .filter({
          hasText: "Set-Content $HOME\\.ssh\\acfs_ed25519.pub",
        })
        .first(),
    ).toBeVisible();
    await expect(
      page.locator("code").filter({ hasText: "type $HOME\\.ssh\\acfs_ed25519.pub" }).first(),
    ).toBeVisible();
    // PowerShell 5.1 drops a literal empty "" argument, so the Windows command
    // must pick the empty-passphrase argument per PowerShell version instead.
    await expect(
      page
        .locator("code")
        .filter({
          hasText: "-N $NoPass",
        })
        .first(),
    ).toBeVisible();
    await expect(
      page
        .locator("code")
        .filter({
          hasText: "PSNativeCommandArgumentPassing",
        })
        .first(),
    ).toBeVisible();
  });

  test("should complete step 4: Rent VPS", async ({ page }) => {
    // Set up prerequisite state
    await page.goto("/wizard/os-selection");
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await page.click('main button:has-text("I saved my public key")');

    // Now on step 4
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/rent-vps"));
    await expect(page.locator("h1").first()).toContainText(/VPS/i);

    // Click continue
    await page.click('main button:has-text("I rented a VPS")');

    // Should navigate to step 5
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/create-vps"));
    expect(new URL(page.url()).searchParams.get("os")).toBe("mac");
  });

  test("should recommend VPS specs from the plan calculator", async ({ page }) => {
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3] });
    await page.goto("/wizard/rent-vps");
    await page.waitForLoadState("domcontentloaded");

    const calculator = page.getByTestId("vps-plan-calculator");
    const summary = page.getByTestId("vps-calculator-summary");

    await expect(calculator).toBeVisible();
    await expect(summary).toContainText("Recommended host");
    await expect(summary).toContainText("64 GB RAM / 16 vCPU");
    // The readiness summary names the recommended plan from VPS_PROVIDERS.
    await expect(summary).toContainText(/Contabo Cloud VPS 16 is the closest listed fit/);

    await calculator.getByRole("button", { name: "25" }).click();
    await calculator.getByRole("button", { name: /Heavy/i }).click();

    await expect(summary).toContainText("192 GB RAM / 96 vCPU");
    await expect(summary).toContainText("listed 48/64 GB VPS plans are undersized");
  });

  test("should hydrate and preserve saved VPS readiness choices", async ({ page }) => {
    // A valid but non-default plan proves the saved choice is hydrated rather than reset.
    const savedSelection = {
      providerId: "ovh",
      planName: "VPS-3",
      ubuntuVersion: "24.04",
      region: "eu",
      targetAgents: 25,
      workloadId: "heavy",
    };
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3] });
    await page.evaluate(
      ({ key, selection }) => localStorage.setItem(key, JSON.stringify(selection)),
      { key: VPS_READINESS_SELECTION_KEY, selection: savedSelection },
    );

    await page.goto("/wizard/rent-vps");
    const calculator = page.getByTestId("vps-plan-calculator");
    const readiness = page.getByTestId("provider-readiness-check");

    await expect(calculator.getByLabel("Target agent count")).toHaveValue("25");
    await expect(calculator.getByRole("button", { name: /Heavy/i })).toHaveAttribute(
      "aria-pressed",
      "true",
    );
    await expect(readiness.getByLabel("Provider")).toHaveValue("ovh");
    await expect(readiness.getByLabel("Plan")).toHaveValue("VPS-3");
    await expect(readiness.getByLabel("Ubuntu image")).toHaveValue("24.04");
    await expect(readiness.getByLabel("Region")).toHaveValue("eu");

    const persistedSelection = await page.evaluate((key) => {
      const value = localStorage.getItem(key);
      return value ? JSON.parse(value) : null;
    }, VPS_READINESS_SELECTION_KEY);
    expect(persistedSelection).toEqual(savedSelection);
  });

  test("should persist the default VPS readiness choice when none is saved", async ({ page }) => {
    // setupWizardState clears localStorage, so nothing is saved for this step.
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3] });

    await page.goto("/wizard/rent-vps");
    const calculator = page.getByTestId("vps-plan-calculator");
    const readiness = page.getByTestId("provider-readiness-check");

    await expect(calculator.getByLabel("Target agent count")).toHaveValue("10");
    await expect(readiness.getByLabel("Ubuntu image")).toHaveValue("26.04");
    const providerId = await readiness.getByLabel("Provider").inputValue();
    const planName = await readiness.getByLabel("Plan").inputValue();
    const region = await readiness.getByLabel("Region").inputValue();

    // The defaults the controls show are exactly what gets persisted.
    await expect
      .poll(async () =>
        page.evaluate((key) => {
          const value = localStorage.getItem(key);
          return value ? JSON.parse(value) : null;
        }, VPS_READINESS_SELECTION_KEY),
      )
      .toEqual({
        providerId,
        planName,
        ubuntuVersion: "26.04",
        region,
        targetAgents: 10,
        workloadId: "standard",
      });
  });

  // Canonicalizes provider ID and agent count, but (since cd75899a) never upgrades
  // an unknown plan or region to the provider's recommendation: they become
  // explicit "not listed" choices, and a recognized image is kept as saved.
  test("should repair stale VPS readiness choices during hydration", async ({ page }) => {
    const staleSelection = {
      providerId: "OVH",
      planName: "retired plan",
      ubuntuVersion: "26.04",
      region: "retired-region",
      targetAgents: 13,
      workloadId: "heavy",
    };
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3] });
    await page.evaluate(
      ({ key, selection }) => localStorage.setItem(key, JSON.stringify(selection)),
      { key: VPS_READINESS_SELECTION_KEY, selection: staleSelection },
    );

    await page.goto("/wizard/rent-vps");
    const calculator = page.getByTestId("vps-plan-calculator");
    const readiness = page.getByTestId("provider-readiness-check");

    await expect(calculator.getByLabel("Target agent count")).toHaveValue("15");
    await expect(readiness.getByLabel("Provider")).toHaveValue("ovh");
    await expect(readiness.getByLabel("Plan")).toHaveValue("custom plan");
    await expect(readiness.getByLabel("Ubuntu image")).toHaveValue("26.04");
    await expect(readiness.getByLabel("Region")).toHaveValue("not-listed");

    await expect
      .poll(async () =>
        page.evaluate((key) => {
          const value = localStorage.getItem(key);
          return value ? JSON.parse(value) : null;
        }, VPS_READINESS_SELECTION_KEY),
      )
      .toEqual({
        providerId: "ovh",
        planName: "custom plan",
        ubuntuVersion: "26.04",
        region: "not-listed",
        targetAgents: 15,
        workloadId: "heavy",
      });
  });

  test("should surface provider readiness states for supported, unknown, and unsafe choices", async ({
    page,
  }, testInfo) => {
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3] });
    await page.goto("/wizard/rent-vps");
    await page.waitForLoadState("domcontentloaded");

    const readiness = page.getByTestId("provider-readiness-check");
    const providerSelect = readiness.getByLabel("Provider");
    const ubuntuSelect = readiness.getByLabel("Ubuntu image");
    const artifactPath = testInfo.outputPath("provider-readiness-matrix.json");
    const matrixLog: Array<{
      readinessCategory: string;
      selectedRecommendation: string;
      expectedLabel: string;
      artifactPath: string;
    }> = [];

    const recordState = async (
      readinessCategory: string,
      selectedRecommendation: string,
      expectedLabel: string,
      expectedSummary: RegExp | string,
    ) => {
      matrixLog.push({
        readinessCategory,
        selectedRecommendation,
        expectedLabel,
        artifactPath,
      });
      await expect(readiness).toContainText(expectedLabel);
      await expect(readiness).toContainText(expectedSummary);
    };

    await recordState(
      "supported",
      "Contabo Cloud VPS 16",
      "Supported",
      "Ready for the selected target.",
    );
    // Cost guardrail (bd-nvw6u): the month-to-month price, and the term that the
    // advertised one needs, without degrading an otherwise ready plan.
    await expect(readiness).toContainText("Monthly cost");
    await expect(readiness).toContainText("About $48/month, paid month to month.");
    await expect(readiness).toContainText("needs a 24-month term");

    await providerSelect.selectOption("other");
    await recordState(
      "unknown",
      "manual spec comparison",
      "Unknown",
      "Not in the ACFS provider table; compare the specs manually.",
    );
    await expect(readiness).toContainText("This plan's cost is not in the ACFS table");

    await providerSelect.selectOption("ovh");
    await expect(readiness.getByLabel("Plan")).toHaveValue("VPS-4");
    // The picker only offers reviewed LTS images, so an unsafe image can only
    // arrive as a saved selection (e.g. one stored before 20.04 was dropped).
    await page.evaluate((key) => {
      const saved = JSON.parse(localStorage.getItem(key) ?? "{}");
      localStorage.setItem(key, JSON.stringify({ ...saved, ubuntuVersion: "20.04" }));
    }, VPS_READINESS_SELECTION_KEY);
    await page.reload();
    await expect(ubuntuSelect).toHaveValue("20.04");
    await expect(readiness.getByLabel("Plan")).toHaveValue("VPS-4");
    await recordState(
      "unsafe",
      "choose Ubuntu 26.04 LTS before checkout",
      "Unsupported",
      /Ubuntu 20\.04 is not a supported ACFS provisioning image/,
    );

    await writeFile(artifactPath, JSON.stringify(matrixLog, null, 2));
    await testInfo.attach("provider-readiness-matrix", {
      path: artifactPath,
      contentType: "application/json",
    });
  });

  test("should complete step 5: Create VPS with IP address", async ({ page }) => {
    // Set up prerequisite state
    await page.goto("/wizard/os-selection");
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await page.click('main button:has-text("I saved my public key")');
    await page.click('main button:has-text("I rented a VPS")');

    // Now on step 5
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/create-vps"));
    expect(new URL(page.url()).searchParams.get("os")).toBe("mac");

    // Check all checklist items
    await checkAllCreateVpsItems(page);

    // Enter IP address (use type() + blur() for cross-browser reliability)
    const ipInput = page.locator("[data-vps-ip-input]");
    await ipInput.clear();
    await ipInput.type("192.168.1.100");
    await ipInput.blur();

    // Wait for validation to show success
    await expect(page.locator('text="Valid IP address"')).toBeVisible({ timeout: 10000 });

    // Click continue
    await page.click('main button:has-text("Continue to SSH")');

    // Should navigate to step 6
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/ssh-connect"));
    const step6Url = new URL(page.url());
    expect(step6Url.searchParams.get("os")).toBe("mac");
    expect(step6Url.searchParams.get("ip")).toBeNull();
  });
});

test.describe("SSH Connect Page - Critical Bug Prevention", () => {
  test("should NOT get stuck on loading spinner when prerequisites are met", async ({ page }) => {
    // This is the critical test for the bug that was fixed
    // Set up localStorage with required data
    await setupWizardState(page, {
      os: "mac",
      ip: "192.168.1.100",
      completedSteps: [1, 2, 3, 4, 5],
    });

    // Navigate to SSH connect page
    await page.goto("/wizard/ssh-connect");

    // Page should load within reasonable time - NOT get stuck on spinner
    // Using LOADING_SPINNER timeout as this tests the hydration race condition
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });
    await expect(page.locator("h1").first()).toContainText(/SSH/i);

    // The IP should be displayed
    await expect(page.locator('code:has-text("192.168.1.100")').first()).toBeVisible();

    // Continue button should be visible and clickable
    await expect(page.locator('main button:has-text("continue")')).toBeVisible();
  });

  test("should show loading spinner briefly then content", async ({ page }) => {
    // This test verifies the loading state transition works correctly
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });

    await page.goto("/wizard/ssh-connect");

    // Content should appear (either immediately or after brief loading)
    // The key is it MUST appear within the timeout, not get stuck
    const h1 = page.locator("h1").first();
    await expect(h1).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });
    // The server's HTML has the heading already; this is the step itself.
    await expect(page.locator("[data-step-rest]")).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // Once h1 is visible, the loading spinner should NOT be visible
    // The loading spinner uses Terminal icon with animate-pulse
    const loadingSpinner = page.locator("svg.animate-pulse");
    await expect(loadingSpinner).not.toBeVisible();
  });

  test("should redirect to create-vps when IP is missing", async ({ page }) => {
    // Set up OS and completed steps, but no IP
    await setupWizardState(page, {
      os: "mac",
      completedSteps: [1, 2, 3, 4, 5],
    });

    // Navigate to SSH connect page
    await page.goto("/wizard/ssh-connect");

    // Should redirect to create-vps (where IP is entered)
    await expect(page).toHaveURL(/\/wizard\/create-vps/, { timeout: TIMEOUTS.NAVIGATION });
  });

  test("should redirect to os-selection when OS is missing", async ({ page }) => {
    // Set up only IP, not OS
    await page.goto("/");
    await page.evaluate(() => {
      localStorage.clear();
      localStorage.setItem("agent-flywheel-vps-ip", "192.168.1.100");
    });

    // Navigate to SSH connect page
    await page.goto("/wizard/ssh-connect");

    // Should redirect to os-selection (first step)
    await expect(page).toHaveURL(/\/wizard\/os-selection/, { timeout: TIMEOUTS.NAVIGATION });
  });

  test("should redirect when both OS and IP are missing", async ({ page }) => {
    // Set up empty state
    await page.goto("/");
    await page.evaluate(() => localStorage.clear());

    // Navigate to SSH connect page
    await page.goto("/wizard/ssh-connect");

    // Should redirect (either to os-selection or create-vps)
    await expect(page).not.toHaveURL(/\/wizard\/ssh-connect/, { timeout: TIMEOUTS.NAVIGATION });
  });

  test("should handle continue button click correctly", async ({ page }) => {
    // Set up complete state
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });

    await page.goto("/wizard/ssh-connect");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // Click continue
    await page.click('main button:has-text("continue")');

    // Should navigate to accounts (step 7 follows ssh-connect step 6)
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/accounts"));
  });

  test("should display correct SSH command with user IP", async ({ page }) => {
    const testIP = "45.67.89.123";
    await setupWizardState(page, { os: "mac", ip: testIP });

    await page.goto("/wizard/ssh-connect");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // The SSH commands should contain the user's IP
    await expect(page.locator(`text=root@${testIP}`).first()).toBeVisible();
    await expect(page.locator(`text=ubuntu@${testIP}`).first()).toBeVisible();
  });

  test("should tell ubuntu fallback users to become root before continuing", async ({ page }) => {
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });

    await page.goto("/wizard/ssh-connect");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });
    // The server's HTML has the heading already; this is the step itself.
    await expect(page.locator("[data-step-rest]")).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    const bodyText = (await page.locator("body").textContent()) ?? "";
    expect(bodyText).toContain('If "root" is disabled, try ubuntu and become root');
    expect(bodyText).toContain("Switch the ubuntu fallback session into a root shell");
    expect(bodyText).toContain("continue only after your prompt ends with");
    await expect(page.locator("code").filter({ hasText: "sudo -i" }).first()).toBeVisible();

    // OVH never lets anyone in as root, so step 1 sends its customers here right away.
    await page.getByRole("link", { name: "sign in as ubuntu" }).click();
    await expect(page).toHaveURL(/#sign-in-as-ubuntu$/);
    await expect(page.getByRole("heading", { name: 'If "root" is disabled' })).toBeInViewport();
  });

  test("should use bare IPv6 hosts in SSH commands", async ({ page }) => {
    const testIP = "2001:db8::10";
    await setupWizardState(page, { os: "mac", ip: testIP });

    await page.goto("/wizard/ssh-connect");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    await expect(page.locator('text="ssh root@2001:db8::10"').first()).toBeVisible();
    await expect(page.locator('text="ssh ubuntu@2001:db8::10"').first()).toBeVisible();
  });
});

test.describe("State Persistence", () => {
  test("should persist OS selection across page reloads", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.getByRole("radio", { name: /Windows/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));

    // Reload the page
    await page.reload();

    // Check localStorage
    const os = await page.evaluate(() => localStorage.getItem("agent-flywheel-user-os"));
    expect(os).toBe("windows");

    // URL query string should also reflect the selection
    expect(new URL(page.url()).searchParams.get("os")).toBe("windows");
  });

  test("should persist VPS IP across page reloads", async ({ page }) => {
    // Set up prerequisite state
    await setupWizardState(page, {
      os: "mac",
      completedSteps: [1, 2, 3, 4],
    });

    await page.goto("/wizard/create-vps");

    // Check all checklist items
    await checkAllCreateVpsItems(page);

    // Enter IP address (use type() + blur() for cross-browser reliability)
    const ipInput = page.locator("[data-vps-ip-input]");
    await ipInput.clear();
    await ipInput.type("10.0.0.50");
    await ipInput.blur();

    // Wait for validation to show success before clicking continue
    await expect(page.locator('text="Valid IP address"')).toBeVisible({ timeout: 10000 });
    await page.click('main button:has-text("Continue to SSH")');

    // Wait for navigation to complete (prevents flaky reads of URL/localStorage)
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/ssh-connect"), {
      timeout: TIMEOUTS.NAVIGATION,
    });

    // Reload to ensure persistence holds across refresh
    await page.reload();

    // Check localStorage
    const ip = await page.evaluate(() => localStorage.getItem("agent-flywheel-vps-ip"));
    expect(ip).toBe("10.0.0.50");

    // When localStorage works, the IP should stay out of the URL.
    expect(new URL(page.url()).searchParams.get("ip")).toBeNull();
  });
});

test.describe("Navigation", () => {
  test("should navigate between steps using sidebar", async ({ page, viewport }) => {
    // Skip on mobile where sidebar is hidden
    if (viewport && viewport.width < 768) {
      test.skip();
    }

    await page.goto("/wizard/os-selection");
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();

    // Now on step 2, click on step 1 in sidebar
    await page.click('text="Choose Your OS"');

    // Should navigate back to step 1
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/os-selection"));
    expect(new URL(page.url()).searchParams.get("os")).toBe("mac");
  });

  test("should show mobile stepper on small screens", async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 667 });
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");

    // Mobile header should show step indicator (text spans elements, so check each part)
    await expect(page.locator('text="Step"').first()).toBeVisible({ timeout: 5000 });
    await expect(page.locator('text="of 13"').first()).toBeVisible();

    // Mobile navigation buttons should be visible at bottom (Back and Next)
    const bottomNav = page.locator(".bottom-nav-safe");
    await expect(bottomNav.getByRole("button", { name: /^Back$/i })).toBeVisible();
    // One forward control at a time: the dock's copy or the page's own button.
    await expect(
      page.locator('[data-testid="wizard-dock-next"], [data-wizard-primary-cta]').first(),
    ).toBeVisible();
  });

  test("should navigate using back button", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();

    // Now on step 2 (URL may include query params)
    await expect(page).toHaveURL(/\/wizard\/install-terminal/);

    // Go back using browser back button
    await page.goBack();

    // Should be back on step 1 (URL may include query params like ?os=mac)
    await expect(page).toHaveURL(/\/wizard\/os-selection/);
  });
});

test.describe("IP Address Validation", () => {
  test("should reject invalid IP addresses", async ({ page }) => {
    // Seed steps 1-4 so create-vps (step 5) is legitimately reachable;
    // otherwise the layout guard redirects away and the IP input detaches
    // mid-interaction, making this test race the post-mount redirect.
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3, 4] });
    await page.goto("/wizard/create-vps");
    await expect(page.locator("h1").first()).toBeVisible();

    const input = page.locator("[data-vps-ip-input]");

    // Clear any existing value and type the invalid IP (more reliable than fill across browsers)
    await input.clear();
    await input.type("invalid-ip");
    await input.blur();

    // Should show error (allow extra time for React state updates)
    await expect(page.getByText(/Please enter a valid IP address/i)).toBeVisible({
      timeout: 10000,
    });
  });

  test("should accept valid IP addresses", async ({ page }) => {
    // Seed steps 1-4 so create-vps (step 5) is legitimately reachable;
    // otherwise the layout guard redirects away and the IP input detaches
    // mid-interaction, making this test race the post-mount redirect.
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3, 4] });
    await page.goto("/wizard/create-vps");
    await expect(page.locator("h1").first()).toBeVisible();

    const input = page.locator("[data-vps-ip-input]");

    // Clear any existing value and type the valid IP
    await input.clear();
    await input.type("8.8.8.8");
    await input.blur();

    // Should show success (allow extra time for React state updates)
    await expect(page.locator('text="Valid IP address"')).toBeVisible({ timeout: 10000 });
  });

  test("should reject out-of-range IP octets", async ({ page }) => {
    // Seed steps 1-4 so create-vps (step 5) is legitimately reachable;
    // otherwise the layout guard redirects away and the IP input detaches
    // mid-interaction, making this test race the post-mount redirect.
    await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3, 4] });
    await page.goto("/wizard/create-vps");
    await expect(page.locator("h1").first()).toBeVisible();

    const input = page.locator("[data-vps-ip-input]");

    // Clear any existing value and type the out-of-range IP
    await input.clear();
    await input.type("256.1.1.1");
    await input.blur();

    // Should show error (allow extra time for React state updates)
    await expect(page.getByText(/Please enter a valid IP address/i)).toBeVisible({
      timeout: 10000,
    });
  });
});

test.describe("Command Card Copy Functionality", () => {
  test("should show copy button on command cards", async ({ page }) => {
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });

    await page.goto("/wizard/ssh-connect");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // Find a command card with copy button
    await expect(page.getByRole("button", { name: /copy/i }).first()).toBeVisible();
  });
});

test.describe("Beginner Guide", () => {
  test("should expand SimplerGuide on click", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");

    // Find and click the SimplerGuide toggle - it MUST be visible
    const guideToggle = page.getByRole("button", { name: /make it simpler/i });
    await expect(guideToggle).toBeVisible({ timeout: 5000 });
    await guideToggle.click();

    // After clicking, the subtitle should change to "Click to collapse"
    await expect(page.getByText(/click to collapse/i)).toBeVisible({ timeout: 5000 });
  });
});

test.describe("Complete Wizard Flow Integration", () => {
  test("should continue from OS selection using detected OS (desktop only)", async ({
    page,
  }, testInfo) => {
    test.skip(/Mobile/i.test(testInfo.project.name), "Auto-detect is disabled on mobile");

    await page.goto("/wizard/os-selection");
    await page.evaluate(() => localStorage.clear());
    await page.reload();
    await page.waitForLoadState("domcontentloaded");

    // On desktop projects, the OS should be auto-detected and the Continue button enabled.
    await expect(page.getByRole("main").getByRole("button", { name: /^continue$/i })).toBeEnabled();
    await page
      .getByRole("main")
      .getByRole("button", { name: /^continue$/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));
    expect(new URL(page.url()).searchParams.get("os")).toMatch(/^(mac|windows)$/);
  });

  test("should complete entire wizard flow from start to finish", async ({ page }) => {
    // Thirteen steps plus the installer acknowledgement; triple the budget so
    // worker contention doesn't turn a passing flow into a timeout.
    test.slow();
    // Start fresh
    await page.goto("/");
    await page.evaluate(() => localStorage.clear());
    await page.waitForLoadState("domcontentloaded");

    // Step 1: Home -> OS Selection
    await page.getByRole("link", { name: /start the wizard/i }).click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/os-selection"));

    // Step 1: Select OS. Confirm the selection registered before continuing:
    // a click dispatched while the step is still mounting is lost, and
    // Continue would then submit the auto-detected OS (the desktop project's
    // user agent is Windows), which this test explicitly asserts against.
    await selectOS(page, /Mac/i);
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));
    expect(new URL(page.url()).searchParams.get("os")).toBe("mac");

    // Step 2: Install Terminal
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/generate-ssh-key"));

    // Step 3: Generate SSH Key
    await page.click('main button:has-text("I saved my public key")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/rent-vps"));

    // Step 4: Rent VPS
    await page.click('main button:has-text("I rented a VPS")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/create-vps"));

    // Step 5: Create VPS
    await checkAllCreateVpsItems(page);
    // Users often paste IPs with surrounding whitespace - test that trimming works
    // Use type() + blur() for cross-browser reliability
    const ipInput = page.locator("[data-vps-ip-input]");
    await ipInput.clear();
    await ipInput.type(" 192.168.1.100 ");
    await ipInput.blur();
    await expect(page.locator('text="Valid IP address"')).toBeVisible({ timeout: 10000 });
    await page.click('main button:has-text("Continue to SSH")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/ssh-connect"));
    const sshConnectUrl = new URL(page.url());
    expect(sshConnectUrl.searchParams.get("os")).toBe("mac");
    expect(sshConnectUrl.searchParams.get("ip")).toBeNull();

    // Step 6: SSH Connect - THE CRITICAL TEST
    // This should NOT get stuck on a loading spinner
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });
    await expect(page.locator("h1").first()).toContainText(/SSH/i);
    await page.click('main button:has-text("continue")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/accounts"));

    // Step 7: Set Up Accounts
    await expect(page.locator("h1").first()).toContainText(/accounts/i);
    await page.click('main button:has-text("continue")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/preflight-check"));

    // Step 8: Pre-Flight Check - check the "passed" checkbox to enable continue button
    await expect(page.locator("h1").first()).toContainText(/pre-?flight|check/i);
    await page.click('label:has-text("Pre-flight passed")');
    await page.click('main button:has-text("continue")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/run-installer"));

    // Step 9: Run Installer
    await expect(page.locator("h1").first()).toContainText(/installer/i);
    await acknowledgeInstallerCommand(page);
    await page.click('main button:has-text("Installation finished")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/reconnect-ubuntu"));

    // Step 10: Reconnect Ubuntu
    await page.click('main button:has-text("I\'m connected as ubuntu")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/verify-key-connection"));

    // Step 11: Verify Key Connection
    await page.click('main button:has-text("My key works, continue")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/status-check"));

    // Step 12: Status Check
    await page.locator("#flywheel-doctor").click();
    await page.click('main button:has-text("Everything looks good!")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/launch-onboarding"));

    // Step 13: Launch Onboarding - Final step!
    await expect(page.locator("h1").first()).toContainText(/congratulations|set up/i);
  });
});

test("a visitor whose saved steps were lost keeps going from the step they opened", async ({
  page,
}) => {
  // The OS and the server address are saved, the list of finished steps is not.
  await page.addInitScript(() => {
    if (sessionStorage.getItem("seeded")) return;
    sessionStorage.setItem("seeded", "1");
    localStorage.clear();
    localStorage.setItem("agent-flywheel-user-os", "mac");
    localStorage.setItem("agent-flywheel-vps-ip", "192.168.1.100");
  });
  await page.goto("/wizard/ssh-connect");
  await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/ssh-connect"));
  await expect
    .poll(() =>
      page.evaluate((key) => JSON.parse(localStorage.getItem(key) ?? "[]"), COMPLETED_STEPS_KEY),
    )
    .toEqual([1, 2, 3, 4, 5]);

  await clickWizardForward(page);
  await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/accounts"));
});

test.describe("A button pressed before the page's scripts have arrived", () => {
  /** Keeps the scripts back until it's called. */
  async function holdScripts(page: Page): Promise<() => void> {
    let release = () => {};
    const released = new Promise<void>((resolve) => {
      release = resolve;
    });
    await page.route("**/_next/static/**/*.js", async (route) => {
      await released;
      await route.continue();
    });
    return release;
  }

  test("picks the computer once they have", async ({ page }) => {
    const release = await holdScripts(page);
    await page.goto("/wizard/os-selection", { waitUntil: "commit" });
    // Not Windows: the test browsers say they run on it, so it's picked without a press.
    const linux = page.getByRole("radio", { name: /linux/i });
    await linux.click();
    await expect(linux).toHaveAttribute("aria-checked", "false");

    release();
    await expect(linux).toHaveAttribute("aria-checked", "true");
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/os-selection"));
  });

  test("goes one step on, however often it was pressed", async ({ page }) => {
    await page.setViewportSize({ width: 390, height: 844 });
    await page.addInitScript((key) => {
      localStorage.setItem("agent-flywheel-user-os", "mac");
      if (!localStorage.getItem(key)) localStorage.setItem(key, "[1,2,3]");
    }, COMPLETED_STEPS_KEY);
    const release = await holdScripts(page);
    await page.goto("/wizard/rent-vps", { waitUntil: "commit" });
    const next = page.getByTestId("wizard-dock-next");
    await next.click();
    await next.click();

    release();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/create-vps"));
    // Long enough for a second press to have gone further.
    await page.waitForTimeout(1500);
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/create-vps"));
    expect(await page.evaluate((key) => localStorage.getItem(key), COMPLETED_STEPS_KEY)).toBe("[1,2,3,4]");
  });
});

test("Windows visitors get a Windows fix for a key file that is too open", async ({ page }) => {
  await setupWizardState(page, { os: "windows", ip: "192.168.1.100" });
  await page.goto("/troubleshooting");
  await page.getByText("Permission Denied (publickey)", { exact: false }).first().click();
  await expect(page.locator("code").filter({ hasText: "icacls $HOME\\.ssh" }).first()).toBeVisible();
  await expect(page.locator("code").filter({ hasText: "chmod 600 ~/.ssh/acfs" })).toHaveCount(0);
});

test.describe("Query Param Fallback", () => {
  test("should honor ?os=windows when localStorage is empty", async ({ page }) => {
    await page.goto("/wizard/install-terminal?os=windows");
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));
    await expect(page.locator("h1").first()).toContainText(/terminal/i);

    // Windows-specific content should render without redirecting.
    // Use .first() because "Windows Terminal" appears multiple times (heading, link, description)
    await expect(page.getByText(/Windows Terminal/i).first()).toBeVisible();
  });

  test("should honor ?os but refuse to import a VPS IP from a deep-link and land on the next reachable step", async ({
    page,
  }) => {
    // Privacy contract: host addresses are never imported from URL query params
    // (lib/userPreferences.ts getVPSIP), so a fresh browser only has step 1
    // implied by ?os. The wizard layout gate (app/wizard/layout.tsx) therefore
    // routes a step-6 deep link to the next reachable step: step 2.
    await page.goto("/wizard/ssh-connect?os=mac&ip=192.168.1.100");
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));
    const url = new URL(page.url());
    expect(url.searchParams.get("os")).toBe("mac");
    expect(url.searchParams.get("ip")).toBeNull();
    expect(
      await page.evaluate(() => window.localStorage.getItem("agent-flywheel-vps-ip")),
    ).toBeNull();
  });
});

test.describe("No localStorage (query-only resilience)", () => {
  test("should complete the wizard when localStorage is unavailable", async ({
    page,
  }, testInfo) => {
    await page.addInitScript(() => {
      const throwing = () => {
        throw new Error("localStorage blocked");
      };
      Storage.prototype.getItem = throwing;
      Storage.prototype.setItem = throwing;
      Storage.prototype.removeItem = throwing;
      Storage.prototype.clear = throwing;
    });

    // Step 1: pick an OS
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");

    // On mobile, auto-detect is disabled, so Continue should start disabled.
    if (/Mobile/i.test(testInfo.project.name)) {
      await expect(
        page.getByRole("main").getByRole("button", { name: /^continue$/i }),
      ).toBeDisabled();
    }

    // Select an OS
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /^continue$/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));
    expect(new URL(page.url()).searchParams.get("os")).toBe("mac");

    // Step 2 -> Step 3
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/generate-ssh-key"));

    // Step 3 -> Step 4
    await page.click('main button:has-text("I saved my public key")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/rent-vps"));

    // Step 4 -> Step 5
    await page.click('main button:has-text("I rented a VPS")');
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/create-vps"));

    // Step 5 -> Step 6 (IP retained in memory, never stored in the URL)
    await checkAllCreateVpsItems(page);

    const ipInput = page.locator("[data-vps-ip-input]");
    await ipInput.clear();
    await ipInput.type("10.10.10.10");
    await ipInput.blur();
    await expect(page.locator('text="Valid IP address"')).toBeVisible({ timeout: 10000 });
    await page.click('main button:has-text("Continue to SSH")');

    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/ssh-connect"));
    const url = new URL(page.url());
    expect(url.searchParams.get("os")).toBe("mac");
    expect(url.searchParams.get("ip")).toBeNull();
    expect(url.searchParams.get("steps")).toBe("1,2,3,4,5");
    await expect(page.locator('code:has-text("10.10.10.10")').first()).toBeVisible();
  });
});

// =============================================================================
// STEP 7: ACCOUNTS - Individual Tests
// =============================================================================
test.describe("Step 7: Accounts Page", () => {
  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });
  });

  test("should make non-essential account signup tracking optional", async ({ page }) => {
    await page.goto("/wizard/accounts");
    await page.waitForLoadState("domcontentloaded");

    await expect(page.locator("h1").first()).toContainText(/accounts/i);
    await expect(page.getByText(/you can wait until installation is complete to sign in/i)).toBeVisible();
    await expect(page.getByLabel("Signed up").first()).toBeVisible();

    await page.getByRole("button", { name: /recommended/i }).click();
    const optionalSignupChecks = page.getByLabel("Optional signup");
    await expect(optionalSignupChecks.first()).toBeVisible();
    await expect(optionalSignupChecks.first()).not.toBeChecked();

    await page
      .getByRole("main")
      .getByRole("button", { name: /continue to pre-flight check/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/preflight-check"));
  });
});

// =============================================================================
// STEP 8: PRE-FLIGHT CHECK - Individual Tests
// =============================================================================
test.describe("Step 8: Pre-Flight Check Page", () => {
  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });
  });

  test("should fetch preflight from the same pinned ref as the installer", async ({ page }) => {
    await page.goto("/wizard/preflight-check?ref=v2.0.0");
    await page.waitForLoadState("domcontentloaded");

    const commandElement = page.locator("code").filter({ hasText: "scripts/preflight.sh" }).first();
    await expect(commandElement).toContainText("/v2.0.0/scripts/preflight.sh");
    await expect(commandElement).not.toContainText("/main/scripts/preflight.sh");
    await expect(commandElement).not.toContainText("$(date +%s)");
  });

  test("should wait for saved pinned ref before exposing the preflight command", async ({
    page,
  }) => {
    await setupWizardState(page, {
      os: "mac",
      ip: "192.168.1.100",
      acfsRef: "release-2026-05-06",
    });

    await page.goto("/wizard/preflight-check");
    await page.waitForLoadState("domcontentloaded");

    const commandElement = page.locator("code").filter({ hasText: "scripts/preflight.sh" }).first();
    await expect(commandElement).toContainText("/release-2026-05-06/scripts/preflight.sh");
    await expect(commandElement).not.toContainText("/main/scripts/preflight.sh");
  });

  test("should preserve the ubuntu-to-root fallback in local-machine mistake guidance", async ({
    page,
  }) => {
    await page.goto("/wizard/preflight-check");
    await page.waitForLoadState("domcontentloaded");

    await expect(page.getByText(/If your provider disabled root login/i)).toBeVisible();
    await expect(
      page.locator("code").filter({ hasText: "ssh ubuntu@192.168.1.100" }).first(),
    ).toBeVisible();
    await expect(page.locator("code").filter({ hasText: "sudo -i" }).first()).toBeVisible();
    await expect(page.getByText(/ubuntu Linux account password/i).first()).toBeVisible();
    await expect(page.getByText(/provider console or root SSH path/i).first()).toBeVisible();
    await expect(page.getByText(/Continue only after your prompt ends with/i)).toBeVisible();
  });
});

// =============================================================================
// STEP 9: RUN INSTALLER - Individual Tests
// =============================================================================
test.describe("Step 9: Run Installer Page", () => {
  test.beforeEach(async ({ page }) => {
    // Set up prerequisite state for step 9
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });
  });

  test("should load run-installer page correctly", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Page should load with correct heading
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.PAGE_LOAD });
    await expect(page.locator("h1").first()).toContainText(/installer/i);
  });

  test("should display the install command", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // The curl command should be visible
    await expect(page.locator("text=curl -fsSL").first()).toBeVisible();
  });

  test("should download redacted handoff runbook artifacts", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    const [jsonDownload] = await Promise.all([
      page.waitForEvent("download"),
      page.getByRole("button", { name: /download json handoff runbook/i }).click(),
    ]);
    const jsonPath = await jsonDownload.path();
    expect(jsonPath).toBeTruthy();
    const jsonText = await readFile(jsonPath!, "utf8");
    let runbook: {
      schema?: string;
      install?: { command?: string };
      support?: { bundleCommand?: string };
      targetHost?: { value?: string };
    };
    try {
      runbook = JSON.parse(jsonText);
    } catch (error) {
      throw new Error(`Downloaded handoff runbook was not valid JSON: ${String(error)}`);
    }

    expect(runbook.schema).toBe("acfs.handoff-runbook.v1");
    expect(runbook.install?.command).toContain("curl -fsSL");
    expect(runbook.support?.bundleCommand).toBe("acfs support-bundle");
    expect(runbook.targetHost?.value).toBe("YOUR_VPS_IPV4");
    expect(jsonText).not.toContain("192.168.1.100");

    const [markdownDownload] = await Promise.all([
      page.waitForEvent("download"),
      page.getByRole("button", { name: /download markdown handoff runbook/i }).click(),
    ]);
    const markdownPath = await markdownDownload.path();
    expect(markdownPath).toBeTruthy();
    const markdownText = await readFile(markdownPath!, "utf8");

    expect(markdownText).toContain("# ACFS Wizard Handoff Runbook");
    expect(markdownText).toContain("acfs support-bundle");
    expect(markdownText).toContain("ssh root@YOUR_VPS_IPV4");
    expect(markdownText).not.toContain("192.168.1.100");
  });

  test("should have copy button for install command", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Copy button should be present
    await expect(page.getByRole("button", { name: /copy/i }).first()).toBeVisible();
  });

  test("should have expandable 'What it installs' section", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Find the details/summary element
    const detailsToggle = page.locator('summary:has-text("What this command installs")');
    await expect(detailsToggle).toBeVisible();

    // Click to expand
    await detailsToggle.click();

    // Should show the resolved module plan (full profile, dependency closure)
    await expect(page.getByText(/\[Phase \d+\] shell\.omz/)).toBeVisible();
    await expect(page.getByText(/\[Phase \d+\] agents\.claude/)).toBeVisible();
  });

  test("should navigate to reconnect-ubuntu on continue", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Click the continue button
    await acknowledgeInstallerCommand(page);
    await page.click('main button:has-text("Installation finished")');

    // Should navigate to step 10 (reconnect-ubuntu)
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/reconnect-ubuntu"));
  });

  test("should show warning about not closing terminal", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Warning message should be visible
    await expect(page.locator("text=/don.t close the terminal/i")).toBeVisible();
  });

  test("should not tell fresh root users to switch before the installer creates the user", async ({
    page,
  }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");
    // The page renders a spinner until its preference queries resolve; wait for
    // the real heading before taking a non-retrying body-text snapshot.
    await expect(page.getByRole("heading", { level: 1 }).first()).toBeVisible({
      timeout: TIMEOUTS.LOADING_SPINNER,
    });
    // The server's HTML has the heading already; this is the step itself.
    await expect(page.locator("[data-step-rest]")).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    let bodyText = (await page.locator("body").textContent()) ?? "";
    expect(bodyText).toContain("Run this command from that root session");
    expect(bodyText).toContain("user automatically during installation");
    expect(bodyText).toContain("Otherwise, stay in the root session");

    await page.getByRole("button", { name: /make it simpler/i }).click();
    bodyText = (await page.locator("body").textContent()) ?? "";
    expect(bodyText).toContain("Make sure you're in the root shell on your VPS");
    expect(bodyText).toContain("before you paste the installer");
    expect(bodyText).toMatch(/If it shows\s*ubuntu@vps:~\$,\s*run\s*sudo -i\s*first/);
    expect(bodyText).toContain("not the VPS root password or your provider website password");
    expect(bodyText).toContain("use root SSH or the provider console instead of retrying sudo");
    expect(bodyText).not.toContain("su - ubuntu");
    expect(bodyText).not.toContain("no password needed");
  });

  test("should have pin-ref toggle checkbox", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Pin checkbox should be visible
    const pinCheckbox = page.locator("#pin-ref");
    await expect(pinCheckbox).toBeVisible();
    // Should be unchecked by default
    await expect(pinCheckbox).not.toBeChecked();
  });

  test("should show pinned ref input when toggle is enabled", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Initially, input should not be visible
    const refInput = page.locator('input[placeholder*="main, v1.0.0"]');
    await expect(refInput).not.toBeVisible();

    // Enable the pin toggle
    await page.locator("#pin-ref").click();

    // Now input should be visible
    await expect(refInput).toBeVisible();
    // Default value should be "main"
    await expect(refInput).toHaveValue("main");
  });

  test("should update command when pinned ref is set", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Get the default command (without pinning)
    const commandElement = page.locator("code").filter({ hasText: "curl -fsSL" }).first();
    const defaultCommand = await commandElement.textContent();
    expect(defaultCommand).not.toContain("ACFS_REF=");
    expect(defaultCommand).not.toContain("--ref");

    // Enable pinning and set a custom ref
    await page.locator("#pin-ref").click();
    const refInput = page.locator('input[placeholder*="main, v1.0.0"]');
    await refInput.clear();
    await refInput.fill("v1.2.3");
    await refInput.blur();

    // Command should now include the pinned ref as an installer argument
    await expect(commandElement).toContainText('--ref "v1.2.3"');
    await expect(commandElement).toContainText("v1.2.3/install.sh");
  });

  test("should include commit SHA in command when pinned", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Enable pinning with a commit SHA
    await page.locator("#pin-ref").click();
    const refInput = page.locator('input[placeholder*="main, v1.0.0"]');
    await refInput.clear();
    await refInput.fill("abc123def456");
    await refInput.blur();

    // Command should include the SHA
    const commandElement = page.locator("code").filter({ hasText: "curl -fsSL" }).first();
    await expect(commandElement).toContainText('--ref "abc123def456"');
    await expect(commandElement).toContainText("abc123def456/install.sh");
  });

  test("should revert to default command when pin toggle is disabled", async ({ page }) => {
    await page.goto("/wizard/run-installer");
    await page.waitForLoadState("domcontentloaded");

    // Enable pinning
    await page.locator("#pin-ref").click();
    const refInput = page.locator('input[placeholder*="main, v1.0.0"]');
    await refInput.clear();
    await refInput.fill("custom-ref");
    await refInput.blur();

    // Verify pinned command
    const commandElement = page.locator("code").filter({ hasText: "curl -fsSL" }).first();
    await expect(commandElement).toContainText('--ref "custom-ref"');

    // Disable pinning
    await page.locator("#pin-ref").click();

    // Command should no longer include the pinned ref argument
    await expect(commandElement).not.toContainText("ACFS_REF=");
    await expect(commandElement).not.toContainText("--ref");
  });
});

// =============================================================================
// STEP 10: RECONNECT UBUNTU - Individual Tests
// =============================================================================
test.describe("Step 10: Reconnect Ubuntu Page", () => {
  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });
  });

  test("should load reconnect-ubuntu page correctly", async ({ page }) => {
    await page.goto("/wizard/reconnect-ubuntu");

    // Page should load without getting stuck on spinner
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });
    await expect(page.locator("h1").first()).toContainText(/reconnect/i);
  });

  test("should NOT get stuck on loading spinner", async ({ page }) => {
    await page.goto("/wizard/reconnect-ubuntu");

    // Content should appear within timeout
    const h1 = page.locator("h1").first();
    await expect(h1).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });
    // The server's HTML has the heading already; this is the step itself.
    await expect(page.locator("[data-step-rest]")).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // Loading spinner should NOT be visible once content loads
    const loadingSpinner = page.locator("svg.animate-spin");
    await expect(loadingSpinner).not.toBeVisible();
  });

  test("should display SSH command with user IP", async ({ page }) => {
    const testIP = "10.20.30.40";
    await setupWizardState(page, { os: "mac", ip: testIP });

    await page.goto("/wizard/reconnect-ubuntu");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // The SSH command should contain the user's IP
    await expect(page.locator(`text=ubuntu@${testIP}`).first()).toBeVisible();
  });

  test("should have Skip button for users already connected as ubuntu", async ({ page }) => {
    await page.goto("/wizard/reconnect-ubuntu");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // Skip button should be visible
    const skipButton = page.locator('button:has-text("Skip")');
    await expect(skipButton).toBeVisible();
  });

  test("should navigate to verify-key-connection when Skip button is clicked", async ({ page }) => {
    await page.goto("/wizard/reconnect-ubuntu");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // Click the skip button
    await page.click('main button:has-text("Skip")');

    // Should navigate to step 11 (verify-key-connection)
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/verify-key-connection"));
  });

  test("should navigate to verify-key-connection on main continue button", async ({ page }) => {
    await page.goto("/wizard/reconnect-ubuntu");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // Click the main continue button
    await page.click('main button:has-text("I\'m connected as ubuntu")');

    // Should navigate to step 11 (verify-key-connection)
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/verify-key-connection"));
  });

  test("should redirect to create-vps when IP is missing", async ({ page }) => {
    await setupWizardState(page, {
      os: "mac",
      completedSteps: [1, 2, 3, 4, 5, 6, 7, 8, 9],
    }); // No IP

    await page.goto("/wizard/reconnect-ubuntu");

    // Should redirect
    await expect(page).toHaveURL(/\/wizard\/create-vps/, { timeout: TIMEOUTS.NAVIGATION });
  });

  test("should show exit command", async ({ page }) => {
    await page.goto("/wizard/reconnect-ubuntu");
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });

    // Should show the exit command
    await expect(page.locator('text="exit"').first()).toBeVisible();
  });
});

// =============================================================================
// STEP 12: STATUS CHECK - Individual Tests
// =============================================================================
test.describe("Step 12: Status Check Page", () => {
  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });
  });

  test("should load status-check page correctly", async ({ page }) => {
    await page.goto("/wizard/status-check");
    await page.waitForLoadState("domcontentloaded");

    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.PAGE_LOAD });
    await expect(page.locator("h1").first()).toContainText(/status check/i);
  });

  test("should display acfs doctor command", async ({ page }) => {
    await page.goto("/wizard/status-check");
    await page.waitForLoadState("domcontentloaded");

    // Doctor command should be visible
    await expect(page.locator('text="acfs doctor"')).toBeVisible();
  });

  test("should display quick spot check commands", async ({ page }) => {
    await page.goto("/wizard/status-check");
    await page.waitForLoadState("domcontentloaded");

    // Quick check commands should be visible (spot checks use the real binary
    // name; the `cc` alias is a shell convenience, not proof of installation)
    await expect(page.locator('text="claude --version"')).toBeVisible();
    await expect(page.locator('text="bun --version"')).toBeVisible();
    await expect(page.locator('text="which tmux"')).toBeVisible();
  });

  test("should have copy buttons for commands", async ({ page }) => {
    await page.goto("/wizard/status-check");
    await page.waitForLoadState("domcontentloaded");

    // Should have at least one copy button
    const copyButtons = page.getByRole("button", { name: /copy/i });
    await expect(copyButtons.first()).toBeVisible();
  });

  test("should show troubleshooting advice", async ({ page }) => {
    await page.goto("/wizard/status-check");
    await page.waitForLoadState("domcontentloaded");

    // Troubleshooting section should mention source ~/.zshrc (use .first() as page may have multiple instances)
    await expect(page.locator("text=/source.*zshrc/i").first()).toBeVisible();
  });

  test("should show GitHub authentication as recommended but non-blocking", async ({ page }) => {
    await page.goto("/wizard/status-check");
    await page.waitForLoadState("domcontentloaded");

    const continueButton = page
      .getByRole("main")
      .getByRole("button", { name: /everything looks good/i });

    await expect(page.getByText("Developer Tools")).toBeVisible();
    await expect(page.getByText("gh auth login")).toBeVisible();
    // The "start with" list is derived from the selected modules (full profile here).
    await expect(page.getByText("Start with the selected tools you need now:")).toBeVisible();
    await expect(page.getByRole("listitem").filter({ hasText: /^GitHub$/ })).toBeVisible();
    await expect(page.getByLabel("Recommended: I logged in to this tool").first()).toBeVisible();
    await expect(continueButton).toBeDisabled();

    await page.locator("#flywheel-doctor").click();
    await expect(continueButton).toBeEnabled();
  });

  test("should navigate to launch-onboarding on continue", async ({ page }) => {
    await page.goto("/wizard/status-check");
    await page.waitForLoadState("domcontentloaded");

    const continueButton = page
      .getByRole("main")
      .getByRole("button", { name: /everything looks good/i });
    const optionalLoginChecks = page.getByLabel("Optional: I logged in to this tool");

    await expect(page.getByText(/only the doctor checkbox is required/i)).toBeVisible();
    await expect(page.getByText(/optional notes for the tools/i)).toBeVisible();
    await expect(optionalLoginChecks.first()).toBeVisible();
    await expect(optionalLoginChecks.first()).not.toBeChecked();
    await expect(continueButton).toBeDisabled();
    await page.locator("#flywheel-doctor").click();
    await expect(continueButton).toBeEnabled();

    // Click continue
    await continueButton.click();

    // Should navigate to step 13 (launch-onboarding)
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/launch-onboarding"));
  });
});

// =============================================================================
// STEP 13: LAUNCH ONBOARDING - Individual Tests
// =============================================================================
test.describe("Step 13: Launch Onboarding Page", () => {
  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, {
      os: "mac",
      ip: "192.168.1.100",
      completedSteps: FINAL_STEP_PREREQUISITES,
    });
    await acknowledgeDoctorRun(page);
  });

  test("should load launch-onboarding page correctly", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.PAGE_LOAD });
    // Should contain congratulations or setup complete message
    await expect(page.locator("h1").first()).toContainText(/congratulations|set up|complete/i);
  });

  test("hands off a reviewed first project and copies the exact interactive command", async ({ page }) => {
    await page.addInitScript(() => {
      Object.defineProperty(navigator, "clipboard", {
        configurable: true,
        value: {
          writeText: async (value: string) => {
            sessionStorage.setItem("first-project-copied-command", value);
          },
        },
      });
    });
    await page.goto("/wizard/launch-onboarding");
    const guide = page.getByTestId("first-project-guidance");
    await expect(guide).toBeVisible({ timeout: TIMEOUTS.PAGE_LOAD });
    await expect(guide.getByRole("heading", { name: "Create your first working project" }))
      .toBeVisible();
    for (const command of ["acfs newproj --guided", "sh scripts/check.sh", "cat FIRST_AGENT_PROMPT.md"]) {
      await expect(guide.getByRole("region", { name: "Command: " + command, exact: true }))
        .toHaveText(command);
    }
    await expect(guide).toContainText("Creating the starter does not run its tests.");
    await expect(guide).toContainText("the project directory itself must be absent or empty");
    await expect(guide).toContainText("GitHub publication defaults to none");
    await expect(guide.getByRole("region", { name: "Command: claude", exact: true })).toBeVisible();
    await expect(guide.getByRole("region", { name: "Command: codex", exact: true })).toBeVisible();
    await expect(page.getByText(
      "mkdir -p /data/projects/my_first_project && cd /data/projects/my_first_project",
      { exact: true },
    )).toHaveCount(0);
    await expect(page.getByText(
      "mkdir /data/projects/my-awesome-app && cd /data/projects/my-awesome-app",
      { exact: true },
    )).toHaveCount(0);

    await guide.getByRole("button", { name: "Copy command", exact: true }).first().click();
    await expect.poll(() => page.evaluate(
      () => sessionStorage.getItem("first-project-copied-command"),
    )).toBe("acfs newproj --guided");
  });

  test("offers guided creation for minimal installations with only their selected agents", async ({ page }) => {
    await page.evaluate(() => localStorage.setItem("agent-flywheel-module-profile", "minimal"));
    await acknowledgeDoctorRun(page);
    await page.goto("/wizard/launch-onboarding");
    await expect(page.getByRole("heading", { level: 1 }))
      .toHaveText("Continue with your selected setup");
    const guide = page.getByTestId("first-project-guidance");
    await expect(guide).toBeVisible();
    await expect(guide.getByRole("region", { name: "Command: claude", exact: true })).toBeVisible();
    await expect(guide.getByRole("region", { name: "Command: codex", exact: true })).toBeVisible();
    await expect(guide.getByRole("region", { name: "Command: agy", exact: true })).toBeVisible();
    await expect(guide.getByRole("region", { name: "Command: gemini", exact: true })).toHaveCount(0);
    const starters = guide.getByRole("list", { name: "Starter toolchains in your install plan" });
    await expect(starters.getByRole("listitem")).toHaveText([
      "Python with the Python 3 standard library", "TypeScript with Bun", "Rust with Cargo", "Go with the Go toolchain",
    ]);
    await expect(page.getByRole("heading", { name: "Open a coding agent" })).toHaveCount(0);
  });

  test("offers a starter without inventing agent installations for guided cloud setups", async ({ page }) => {
    await page.evaluate(() => {
      localStorage.setItem("agent-flywheel-module-profile", "cloud-only");
      localStorage.setItem("agent-flywheel-wizard-setup-profile", JSON.stringify("cloud-only"));
    });
    await acknowledgeDoctorRun(page);
    await page.goto("/wizard/launch-onboarding");
    const guide = page.getByTestId("first-project-guidance");
    await expect(guide).toBeVisible({ timeout: TIMEOUTS.PAGE_LOAD });
    await expect(guide).toContainText("No coding agent was included in this setup.");
    const starters = guide.getByRole("list", { name: "Starter toolchains in your install plan" });
    await expect(starters.getByRole("listitem")).toHaveText([
      "Python with the Python 3 standard library", "TypeScript with Bun",
    ]);
    await expect(guide.getByRole("region", { name: "Command: acfs newproj --guided", exact: true }))
      .toBeVisible();
    for (const command of ["claude", "codex", "agy", "gemini"]) {
      await expect(guide.getByRole("region", { name: "Command: " + command, exact: true }))
        .toHaveCount(0);
    }
    await expect(page.getByRole("heading", { name: "Use your cloud tools" })).toBeVisible();
  });

  for (const profile of ["agents-only", "cloud-only", "stack-only"]) {
    test(`does not offer the unselected project CLI for ${profile}`, async ({ page }) => {
      await page.evaluate((value) => {
        localStorage.setItem("agent-flywheel-module-profile", value);
      }, profile);
      await acknowledgeDoctorRun(page);
      await page.goto("/wizard/launch-onboarding");
      await expect(page.getByRole("heading", { level: 1 }))
        .toHaveText("Continue with your selected setup");
      await expect(page.getByTestId("first-project-guidance")).toHaveCount(0);
      await expect(page.getByRole("region", { name: "Command: acfs newproj --guided", exact: true }))
        .toHaveCount(0);
      if (profile === "agents-only") {
        await expect(page.getByRole("heading", { name: "Open a coding agent" })).toBeVisible();
      }
    });
  }

  test("keeps first-project guidance bound to the acknowledged full installation while editing a draft", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    const guide = page.getByTestId("first-project-guidance");
    await expect(guide).toBeVisible({ timeout: TIMEOUTS.PAGE_LOAD });
    const cloudDraft = page.getByRole("group", { name: "Profile selection" })
      .getByRole("button", { name: "Cloud only", exact: true });
    await cloudDraft.click();
    await expect(cloudDraft).toHaveAttribute("aria-pressed", "true");
    await expect(guide).toBeVisible();
    const starters = guide.getByRole("list", { name: "Starter toolchains in your install plan" });
    await expect(starters).toContainText("Rust with Cargo");
    await expect(starters).toContainText("Go with the Go toolchain");
    await expect(guide.getByRole("region", { name: "Command: claude", exact: true })).toBeVisible();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/launch-onboarding"));
  });

  test("editing a full-install draft cannot enable project creation on an acknowledged cloud subset", async ({ page }) => {
    await page.evaluate(() => localStorage.setItem("agent-flywheel-module-profile", "cloud-only"));
    await acknowledgeDoctorRun(page);
    await page.goto("/wizard/launch-onboarding");
    await expect(page.getByRole("heading", { level: 1 }))
      .toHaveText("Continue with your selected setup");
    const fullDraft = page.getByRole("group", { name: "Profile selection" })
      .getByRole("button", { name: "Full", exact: true });
    await fullDraft.click();
    await expect(fullDraft).toHaveAttribute("aria-pressed", "true");
    await expect(page.getByTestId("first-project-guidance")).toHaveCount(0);
    await expect(page.getByRole("heading", { name: "Open a coding agent" })).toHaveCount(0);
    await expect(page.getByRole("heading", { name: "Use your cloud tools" })).toBeVisible();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/launch-onboarding"));
  });

  test("should display onboarding command", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Onboarding command should be visible ("onboard" appears in more than
    // one code snippet on this page, so scope to the first match).
    await expect(page.locator('text="onboard"').first()).toBeVisible();
  });

  test("should be the final step with no next button", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // This is the final step of the wizard - it should have learning hub CTAs
    // but should NOT have a standard wizard "Next" navigation button
    const learningHubButton = page.locator('button:has-text("Start Learning Hub")');
    const nextStepButton = page.locator('button:has-text("Next Step")');

    // Should have the Learning Hub CTA
    await expect(learningHubButton).toBeVisible();

    // Should NOT have a standard "Next Step" navigation (this is the final step)
    const nextStepCount = await nextStepButton.count();
    expect(nextStepCount).toBe(0);
  });

  test("should show celebration/success messaging", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Should have positive messaging in the main heading
    await expect(page.locator("h1").first()).toContainText(/congratulations|set up|ready/i);
  });

  test("should present Codex and Antigravity authentication as optional follow-up", async ({
    page,
  }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    await expect(
      page.getByRole("heading", {
        name: /authenticate the ai tools you plan to use/i,
      }),
    ).toBeVisible();
    await expect(page.getByText(/start with claude code/i)).toBeVisible();
    await expect(page.getByText(/codex and antigravity can wait/i)).toBeVisible();
    await expect(page.getByText(/antigravity cli \(optional\)/i)).toBeVisible();
    await expect(page.getByText(/sign in with your google account/i)).toBeVisible();
    await expect(
      page.getByText(/before using ai coding assistants, you need to authenticate them/i),
    ).toHaveCount(0);
    // The retired Gemini-CLI API-key path must be gone (no GEMINI_API_KEY instructions).
    await expect(page.getByText(/your-gemini-api-key/i)).toHaveCount(0);
    await expect(page.getByText(/mkdir -p ~\/\.gemini/i)).toHaveCount(0);
  });

  test("should redirect to status-check when final-step prerequisites are missing", async ({
    page,
  }) => {
    // Seed steps 1-12 but leave the doctor check unmarked, so the final step's
    // own guard (not the generic access guard) is what redirects. Clearing all
    // state instead would correctly fall back to os-selection via the layout
    // guard, which is a different code path than this test intends to cover.
    await setupWizardState(page, {
      os: "mac",
      ip: "192.168.1.100",
      completedSteps: FINAL_STEP_PREREQUISITES,
    });

    await page.goto("/wizard/launch-onboarding");
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/status-check"));
  });

  test("should return to launch-onboarding from the Windows detour when opened there", async ({
    page,
  }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.getByRole("link", { name: /windows user\? set up one-click vps access/i }).click();
    await expect(page).toHaveURL(/\/wizard\/windows-terminal-setup/);

    await page.getByRole("button", { name: /back to previous page/i }).click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/launch-onboarding"));
  });
});

// =============================================================================
// CREATE VPS - Button Disabled State Tests
// =============================================================================
test("existing VPS skips purchase and preserves the server's real release through SSH", async ({ page }) => {
  await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3] });
  await page.goto("/wizard/rent-vps");
  await page.getByRole("button", { name: "Use a VPS I already have" }).click();
  await expect(page.getByRole("heading", { name: "Set up your existing VPS" })).toBeVisible();

  const next = page.locator("[data-wizard-primary-cta]");
  await page.getByLabel("IP address", { exact: true }).fill("203.0.113.42");
  await page.getByLabel("I can sign in to this server with root or sudo access").click();
  await expect(next).toBeDisabled();
  await page.getByLabel("Which Ubuntu LTS release is running on this server?").selectOption("24.04");
  await expect(page.getByText("Continue to SSH for an installation that keeps Ubuntu 24.04 LTS.")).toBeVisible();
  await clickWizardForward(page);
  await expect(page.getByRole("heading", { name: "Connect to your existing VPS" })).toBeVisible();
  await expect(page.getByText("203.0.113.42", { exact: true })).toBeVisible();
  await expect(page.getByText("Which password to use")).toHaveCount(0);
  await page.reload();
  await expect(page.getByRole("heading", { name: "Connect to your existing VPS" })).toBeVisible();
  expect(await page.evaluate((key) => JSON.parse(localStorage.getItem(key) ?? "[]"), COMPLETED_STEPS_KEY))
    .toEqual([1, 2, 3, 4, 5]);
  await expect(page.getByRole("heading", { name: "Install ACFS on Ubuntu 24.04 LTS" })).toBeVisible();
  const command = page.locator("code").filter({ hasText: "install.sh" }).first();
  await expect(command).toContainText("--mode");
  await expect(command).toContainText("--skip-ubuntu-upgrade");
  await expect(command).not.toContainText("--target-ubuntu");
  await expect(page.getByText("acfs doctor", { exact: true }).first()).toBeVisible();
  await expect(page.locator("[data-wizard-primary-cta]")).toHaveCount(0);
  await page.goto("/wizard/create-vps");
  await page.getByLabel(/Upgrade this server to Ubuntu/).click();
  await clickWizardForward(page);
  await expect(page.getByRole("heading", { name: "Connect to your existing VPS" })).toBeVisible();
  await clickWizardForward(page);
  await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/accounts"));

  await page.goto("/wizard/rent-vps");
  await page.locator("[data-wizard-primary-cta]").click();
  await expect(createVpsCheckboxes(page)).toHaveCount(4);
  await expect(page.locator("[data-wizard-primary-cta]")).toBeDisabled();
});

test("existing VPS keeps admin access when the release is picked before the page re-renders", async ({ page }) => {
  await setupWizardState(page, { os: "mac", completedSteps: [1, 2, 3] });
  await page.goto("/wizard/rent-vps");
  await page.getByRole("button", { name: "Use a VPS I already have" }).click();
  await expect(page.getByRole("heading", { name: "Set up your existing VPS" })).toBeVisible();

  const admin = page.getByLabel("I can sign in to this server with root or sudo access");
  const adminBox = await admin.elementHandle();
  const releaseSelect = await page.getByLabel("Which Ubuntu LTS release is running on this server?").elementHandle();
  // Both inputs land in one task, before the checklist query re-renders, as
  // they can for a fast user on a slow device. The tick must survive.
  await page.evaluate(([box, select]) => {
    (box as HTMLElement).click();
    (select as HTMLSelectElement).value = "24.04";
    (select as HTMLSelectElement).dispatchEvent(new Event("change", { bubbles: true }));
  }, [adminBox, releaseSelect] as const);

  await expect(admin).toBeChecked();
  await expect(page.getByText("Continue to SSH for an installation that keeps Ubuntu 24.04 LTS.")).toBeVisible();
  await page.getByLabel("IP address", { exact: true }).fill("203.0.113.42");
  await expect(page.locator("[data-wizard-primary-cta]").first()).toBeEnabled();
});

for (const release of ["22.04", "24.04"]) {
  test(`returning visitors keep Ubuntu ${release} on bookmarked installation steps`, async ({ page }) => {
    const completedSteps = Array.from({ length: 13 }, (_, index) => index + 1);
    await setupWizardState(page, { os: "mac", ip: "203.0.113.42", completedSteps });
    await page.evaluate((version) => {
      localStorage.setItem("agent-flywheel-create-vps-checklist", JSON.stringify([
        "existing-vps", "existing-admin-access", version,
      ]));
    }, release);
    const choices = "?mode=safe&profile=agents-only&ref=release%2Fv1.2&user=developer";

    // Completed steps are deliberately retained from a previous setup. They
    // cannot authorize an OS upgrade that the current server choice excludes.
    for (const step of ["run-installer", "status-check", "launch-onboarding"]) {
      await page.goto(`/wizard/${step}${choices}`);
      await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/ssh-connect"));
      await expect(page.getByRole("heading", {
        name: `Install ACFS on Ubuntu ${release} LTS`,
      })).toBeVisible();
      const command = page.locator("code").filter({ hasText: "install.sh" }).first();
      await expect(command).toContainText("--skip-ubuntu-upgrade");
      await expect(command).not.toContainText("--target-ubuntu");
      await expect(command).toContainText("--mode safe");
      await expect(command).toContainText('--profile "agents-only"');
      await expect(command).toContainText('--ref "release/v1.2"');
      await expect(command).toContainText('TARGET_USER="developer"');
    }
    expect(await page.evaluate(
      (key) => JSON.parse(localStorage.getItem(key) ?? "[]"), COMPLETED_STEPS_KEY,
    )).toEqual(completedSteps);

    // Optional terminal help remains available without mounting an installer.
    await page.goto(`/wizard/windows-terminal-setup${choices}`);
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/windows-terminal-setup"));

    // The existing explicit upgrade opt-in still unlocks the regular wizard.
    await page.goto(`/wizard/create-vps${choices}`);
    await page.getByLabel(/Upgrade this server to Ubuntu/).click();
    await page.goto(`/wizard/run-installer${choices}`);
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/run-installer"));
    const upgraded = page.locator("code").filter({ hasText: "install.sh" }).first();
    await expect(upgraded).toContainText("--target-ubuntu=26.04");
    await expect(upgraded).not.toContainText("--skip-ubuntu-upgrade");
    await expect(upgraded).toContainText('--profile "agents-only"');
  });
}

test.describe("Create VPS - Button Disabled States", () => {
  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, { os: "mac" });
  });

  test("should have disabled button when no checkboxes are checked", async ({ page }) => {
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    // Enter valid IP but don't check any boxes
    const ipInput = page.locator("[data-vps-ip-input]");
    await ipInput.clear();
    await ipInput.type("192.168.1.100");
    await ipInput.blur();
    await expect(page.locator('text="Valid IP address"')).toBeVisible({
      timeout: TIMEOUTS.VALIDATION,
    });

    // Continue button should be disabled
    const continueButton = page.locator('main button:has-text("Continue to SSH")');
    await expect(continueButton).toBeDisabled();
  });

  test("should have disabled button when only some checkboxes are checked", async ({ page }) => {
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    // Check only the first checkbox
    const checkboxes = createVpsCheckboxes(page);
    await expect(checkboxes).toHaveCount(CREATE_VPS_CHECKLIST_SIZE);
    await checkboxes.first().click();
    await expect(checkboxes.first()).toHaveAttribute("aria-checked", "true");

    // Enter valid IP - button should still be disabled (not all checkboxes checked)
    const ipInput = page.locator("[data-vps-ip-input]");
    await ipInput.clear();
    await ipInput.type("192.168.1.100");
    await ipInput.blur();
    await expect(page.locator('text="Valid IP address"')).toBeVisible({
      timeout: TIMEOUTS.VALIDATION,
    });

    const continueButton = page.locator('main button:has-text("Continue to SSH")');
    await expect(continueButton).toBeDisabled();
  });

  test("should have disabled button when IP is empty", async ({ page }) => {
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    // Check all checkboxes
    await checkAllCreateVpsItems(page);

    // Don't enter IP - button should be disabled
    const continueButton = page.locator('main button:has-text("Continue to SSH")');
    await expect(continueButton).toBeDisabled();
  });

  test("should have disabled button when IP is invalid", async ({ page }) => {
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    // Check all checkboxes
    await checkAllCreateVpsItems(page);

    // Enter invalid IP
    const ipInput = page.locator("[data-vps-ip-input]");
    await ipInput.clear();
    await ipInput.type("not-an-ip");
    await ipInput.blur();

    // Wait for validation error
    await expect(page.getByText(/Please enter a valid IP address/i)).toBeVisible({
      timeout: TIMEOUTS.VALIDATION,
    });

    // Continue button should be disabled
    const continueButton = page.locator('main button:has-text("Continue to SSH")');
    await expect(continueButton).toBeDisabled();
  });

  test("should enable button only when ALL requirements are met", async ({ page }) => {
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    // Check all checkboxes
    await checkAllCreateVpsItems(page);

    // Enter valid IP
    const ipInput = page.locator("[data-vps-ip-input]");
    await ipInput.clear();
    await ipInput.type("192.168.1.100");
    await ipInput.blur();
    await expect(page.locator('text="Valid IP address"')).toBeVisible({
      timeout: TIMEOUTS.VALIDATION,
    });

    // NOW button should be enabled
    const continueButton = page.locator('main button:has-text("Continue to SSH")');
    await expect(continueButton).toBeEnabled();
  });

  test("should count checkboxes correctly (expect 4 items)", async ({ page }) => {
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    // Should have 4 checklist items as defined in CHECKLIST_ITEMS
    await expect(createVpsCheckboxes(page)).toHaveCount(4);
  });
});

// =============================================================================
// FORM VALIDATION - Error Visibility Tests
// =============================================================================
test.describe("Form Validation - Error States", () => {
  test("should show error immediately on invalid IP blur", async ({ page }) => {
    await setupWizardState(page, { os: "mac" });
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    const input = page.locator("[data-vps-ip-input]");
    await input.clear();
    await input.type("abc");
    await input.blur();

    // Error should appear
    await expect(page.getByText(/Please enter a valid IP address/i)).toBeVisible({
      timeout: 10000,
    });
  });

  test("should clear error when valid IP is entered", async ({ page }) => {
    await setupWizardState(page, { os: "mac" });
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    const input = page.locator("[data-vps-ip-input]");

    // Clear any existing value and type the invalid IP (more reliable than fill across browsers)
    await input.clear();
    await input.type("invalid");
    await input.blur();

    // Should show error (allow extra time for React state updates)
    await expect(page.getByText(/Please enter a valid IP address/i)).toBeVisible({
      timeout: 10000,
    });

    // Now enter valid
    await input.clear();
    await input.type("192.168.1.1");
    await input.blur();

    // Error should disappear, success should appear
    await expect(page.getByText(/Please enter a valid IP address/i)).not.toBeVisible();
    await expect(page.locator('text="Valid IP address"')).toBeVisible({ timeout: 10000 });
  });

  test("should validate various IP edge cases", async ({ page }) => {
    await setupWizardState(page, { os: "mac" });
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    const input = page.locator("[data-vps-ip-input]");

    // Test empty string
    await input.clear();
    await input.blur();
    // No error for empty (only shows on submit attempt)

    // Test partial IP
    await input.clear();
    await input.type("192.168");
    await input.blur();
    await expect(page.getByText(/Please enter a valid IP address/i)).toBeVisible({
      timeout: 10000,
    });

    // Test valid edge cases
    await input.clear();
    await input.type("0.0.0.0");
    await input.blur();
    await expect(page.locator('text="Valid IP address"')).toBeVisible({ timeout: 10000 });

    await input.clear();
    await input.type("255.255.255.255");
    await input.blur();
    await expect(page.locator('text="Valid IP address"')).toBeVisible({ timeout: 10000 });
  });
});

// =============================================================================
// EDGE CASES - Page Reload, Browser Navigation
// =============================================================================
test.describe("Edge Cases - Reload and Navigation", () => {
  test("should maintain state after page reload mid-wizard", async ({ page }) => {
    // Go through first few steps
    await page.goto("/wizard/os-selection");
    await page.evaluate(() => localStorage.clear());
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));

    // Reload the page
    await page.reload();
    await page.waitForLoadState("domcontentloaded");

    // State should be preserved
    const os = await page.evaluate(() => localStorage.getItem("agent-flywheel-user-os"));
    expect(os).toBe("mac");

    // Should still be on install-terminal (not redirected)
    await expect(page).toHaveURL(/\/wizard\/install-terminal/);
  });

  test("should handle multiple rapid back/forward navigations", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.evaluate(() => localStorage.clear());
    await page.getByRole("radio", { name: /Mac/i }).click();
    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));

    await page
      .getByRole("main")
      .getByRole("button", { name: /continue/i })
      .click();
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/generate-ssh-key"));

    // Back/forward navigation - wait for URL changes to complete
    await page.goBack();
    await expect(page).toHaveURL(/\/wizard\/install-terminal/, { timeout: TIMEOUTS.NAVIGATION });

    await page.goBack();
    await expect(page).toHaveURL(/\/wizard\/os-selection/, { timeout: TIMEOUTS.NAVIGATION });

    await page.goForward();
    await expect(page).toHaveURL(/\/wizard\/install-terminal/, { timeout: TIMEOUTS.NAVIGATION });

    // Page should still be functional
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.PAGE_LOAD });
  });

  test("should handle direct URL access to any step with proper state", async ({ page }) => {
    // Set up complete state
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });

    // Access step 9 directly
    await page.goto("/wizard/status-check");

    // Should load correctly (not redirect) since we have all required state
    await expect(page.locator("h1").first()).toBeVisible({ timeout: TIMEOUTS.PAGE_LOAD });
    await expect(page.locator("h1").first()).toContainText(/status check/i);
  });

  test("should handle bookmark to middle step without state", async ({ page }) => {
    // Clear all state
    await page.goto("/");
    await page.evaluate(() => localStorage.clear());

    // Try to access step 6 directly without any state
    await page.goto("/wizard/ssh-connect");

    // Should redirect somewhere (not stay on ssh-connect)
    await expect(page).not.toHaveURL(/\/wizard\/ssh-connect/, { timeout: TIMEOUTS.NAVIGATION });
  });
});

// =============================================================================
// MOBILE NAVIGATION - Button Tests
// =============================================================================
test.describe("Mobile Navigation", () => {
  test.beforeEach(async ({ page }) => {
    // Set mobile viewport
    await page.setViewportSize({ width: 375, height: 667 });
  });

  test("should show mobile navigation buttons at bottom", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");

    const bottomNav = page.locator(".bottom-nav-safe");
    await expect(bottomNav.getByRole("button", { name: /^Back$/i })).toBeVisible({
      timeout: TIMEOUTS.PAGE_LOAD,
    });
    // The dock's forward button only shows while the page's own primary
    // button is off screen (one forward control at a time), so assert that
    // exactly one forward affordance is available.
    await expect(
      page.locator('[data-testid="wizard-dock-next"], [data-wizard-primary-cta]').first(),
    ).toBeVisible();
  });

  test("should have Back button disabled on first step", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");

    const bottomNav = page.locator(".bottom-nav-safe");
    const backButton = bottomNav.getByRole("button", { name: /^Back$/i });
    await expect(backButton).toBeDisabled();
  });

  test("should navigate forward using mobile Next button", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");

    // Select OS first
    await page.getByRole("radio", { name: /Mac/i }).click();

    // Click mobile Next button (the dock mirrors the page button and hides
    // while that button is on screen; scroll to the top so the dock's copy
    // is the visible forward control, falling back to the page button).
    await page.evaluate(() => window.scrollTo(0, 0));
    await clickWizardForward(page);

    // Should navigate to step 2
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));
  });

  test("should navigate back using mobile Back button", async ({ page }) => {
    // Start on step 2
    await page.goto("/wizard/os-selection");
    await page.getByRole("radio", { name: /Mac/i }).click();

    const bottomNav = page.locator(".bottom-nav-safe");
    await page.evaluate(() => window.scrollTo(0, 0));
    await clickWizardForward(page);
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/install-terminal"));

    // Now click Back
    await bottomNav.getByRole("button", { name: /^Back$/i }).click();

    // Should be back on step 1
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/os-selection"));
  });

  test("should show mobile step indicator", async ({ page }) => {
    await page.goto("/wizard/generate-ssh-key?os=mac");
    await page.waitForLoadState("domcontentloaded");

    // Mobile header should show step indicator
    await expect(page.getByText(/Step \d+ of \d+/).first()).toBeVisible({ timeout: 5000 });
  });

  test("should hide desktop sidebar on mobile", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");

    // Desktop sidebar should not be visible
    const sidebar = page.locator("aside");
    await expect(sidebar).toHaveCount(1);
    await expect(sidebar).not.toBeVisible();
  });
});

// =============================================================================
// OS SELECTION - Additional Tests
// =============================================================================
test.describe("OS Selection - Edge Cases", () => {
  test("should require OS selection before continue on mobile", async ({ page }, testInfo) => {
    // This test is specifically for mobile where auto-detect is disabled
    test.skip(!/Mobile/i.test(testInfo.project.name), "Only runs on mobile");

    await page.goto("/wizard/os-selection");
    await page.evaluate(() => localStorage.clear());
    await page.reload();
    await page.waitForLoadState("domcontentloaded");

    // On mobile, Continue should be disabled until OS is selected
    await expect(
      page.getByRole("main").getByRole("button", { name: /^continue$/i }),
    ).toBeDisabled();

    // Select an OS
    await page.getByRole("radio", { name: /Mac/i }).click();

    // Now Continue should be enabled
    await expect(page.getByRole("main").getByRole("button", { name: /^continue$/i })).toBeEnabled();
  });

  test("should show detected badge on matching OS card", async ({ page }, testInfo) => {
    test.skip(/Mobile/i.test(testInfo.project.name), "Auto-detect disabled on mobile");

    await page.goto("/wizard/os-selection");
    await page.evaluate(() => localStorage.clear());
    await page.reload();
    await page.waitForLoadState("domcontentloaded");

    // There should be a "Detected" or "Selected" badge visible
    // (depending on whether user has clicked it)
    await expect(page.locator("text=/Detected|Selected/")).toBeVisible({
      timeout: TIMEOUTS.PAGE_LOAD,
    });
  });

  test("should toggle selection between Mac and Windows", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.evaluate(() => localStorage.clear());
    await page.reload();
    await page.waitForLoadState("domcontentloaded");

    // Select Mac
    await page.getByRole("radio", { name: /Mac/i }).click();
    await expect(page.getByRole("radio", { name: /Mac/i })).toHaveAttribute("aria-checked", "true");

    // Select Windows
    await page.getByRole("radio", { name: /Windows/i }).click();
    await expect(page.getByRole("radio", { name: /Windows/i })).toHaveAttribute(
      "aria-checked",
      "true",
    );
    await expect(page.getByRole("radio", { name: /Mac/i })).toHaveAttribute(
      "aria-checked",
      "false",
    );
  });
});

// =============================================================================
// ACCESSIBILITY - Basic A11y Tests
// =============================================================================
test.describe("Accessibility", () => {
  test("should have proper heading hierarchy", async ({ page }) => {
    await page.goto("/wizard/os-selection");
    await page.waitForLoadState("domcontentloaded");

    // h1 should be visible. Wait for it before counting: count() is a one-shot
    // snapshot and can land on the provider's loading state (no heading yet).
    await expect(page.locator("h1").first()).toBeVisible();

    // Should have exactly one h1
    expect(await page.locator("h1").count()).toBe(1);
  });

  test("should have accessible buttons", async ({ page }) => {
    await setupWizardState(page, { os: "mac", ip: "192.168.1.100" });
    await page.goto("/wizard/ssh-connect");
    await page.waitForLoadState("domcontentloaded");

    // Continue button should be accessible
    const continueButton = page.getByRole("main").getByRole("button", { name: /continue/i });
    await expect(continueButton).toBeVisible();
    await expect(continueButton).toBeEnabled();
  });

  test("should have accessible form inputs", async ({ page }) => {
    await setupWizardState(page, { os: "mac" });
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    // IP input should be accessible
    const input = page.locator("[data-vps-ip-input]");
    await expect(input).toBeVisible();
    await expect(input).toBeEnabled();
  });

  test("should have accessible checkboxes", async ({ page }) => {
    await setupWizardState(page, { os: "mac" });
    await page.goto("/wizard/create-vps");
    await page.waitForLoadState("domcontentloaded");

    // Checkboxes should have proper role
    const checkboxes = createVpsCheckboxes(page);
    await expect(checkboxes).toHaveCount(CREATE_VPS_CHECKLIST_SIZE);

    // First checkbox should be clickable
    await checkboxes.first().click();
    await expect(checkboxes.first()).toHaveAttribute("aria-checked", "true");
  });
});

// =============================================================================
// COMMAND BUILDER - E2E Tests (bd-31ps.4.3)
// =============================================================================
test.describe("Command Builder Panel", () => {
  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, {
      os: "mac",
      ip: "192.168.1.100",
      completedSteps: FINAL_STEP_PREREQUISITES,
    });
    await acknowledgeDoctorRun(page);
  });

  test("should display command builder on launch-onboarding page", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Command builder panel should be visible
    await expect(page.locator('text="Your Commands"')).toBeVisible();
  });

  test("should show SSH root command with stored IP", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // SSH root command should include the stored IP
    await expect(page.locator('text="ssh root@192.168.1.100"')).toBeVisible();
  });

  test("should show installer command in vibe mode by default", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Installer command should include --mode vibe
    await expect(page.locator("code").filter({ hasText: "--mode vibe" }).first()).toBeVisible();
  });

  test("should update installer command when mode is changed to safe", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Click on Safe mode button
    const safeModeBtn = page.locator('button:has-text("Safe")');
    await safeModeBtn.click();

    // Installer command should now include --mode safe
    await expect(page.locator("code").filter({ hasText: "--mode safe" }).first()).toBeVisible();
  });

  test("should persist a module profile and expose its resolved plan", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    const minimalProfile = page.getByRole("button", { name: "Minimal", exact: true });
    await minimalProfile.click();
    await expect(minimalProfile).toHaveAttribute("aria-pressed", "true");

    const installerCommand = page.locator("code").filter({ hasText: "curl -fsSL" }).first();
    await expect(installerCommand).toContainText('--profile "minimal"');
    await expect(page).toHaveURL(/(?:\?|&)profile=minimal(?:&|$)/);

    await page.getByRole("button", { name: /Install Plan:/ }).click();
    await expect(page.getByText(/Included Modules \(\d+\):/)).toBeVisible();
    await expect(page.getByText(/Skipped Modules \(\d+\):/)).toBeVisible();
    await expect(page.getByText(/dependency of /).first()).toBeVisible();

    const copyInstaller = page.getByRole("button", { name: "Copy Run installer command" });
    await copyInstaller.click();
    await expect(copyInstaller.locator("svg.text-green")).toBeVisible();

    // Edits keep this visit's verified unlock, but a fresh load re-derives the
    // context: the persisted profile no longer matches the doctor run, so the
    // final step re-gates to Status Check for the exact minimal command.
    await page.reload();
    await expect(page).toHaveURL(/\/wizard\/status-check(?:\?|$)/);
    await acknowledgeDoctorRun(page);
    await page.goto("/wizard/launch-onboarding");
    await expect(page.locator("code").filter({ hasText: "curl -fsSL" }).first()).toContainText(
      '--profile "minimal"',
    );
  });

  test("should show advanced settings when clicked", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Advanced settings should be hidden initially
    const usernameInput = page.locator("#cb-user");
    await expect(usernameInput).not.toBeVisible();

    // Click Advanced toggle
    await page.click('main button:has-text("Advanced")');

    // Now username and ref inputs should be visible
    await expect(usernameInput).toBeVisible();
    await expect(page.locator("#cb-ref")).toBeVisible();
  });

  test("should update SSH user command when username is changed", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Default should show ubuntu user
    await expect(page.locator('text="SSH as ubuntu"')).toBeVisible();

    // Open advanced settings
    await page.click('main button:has-text("Advanced")');

    // Change username
    const usernameInput = page.locator("#cb-user");
    await usernameInput.clear();
    await usernameInput.fill("devuser");
    await usernameInput.blur();

    // Command label and command should update
    await expect(page.locator('text="SSH as devuser"')).toBeVisible();
    await expect(
      page.locator("code").filter({ hasText: "devuser@192.168.1.100" }).first(),
    ).toBeVisible();
  });

  test("should include --ref in installer command when ref is set", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Open advanced settings
    await page.click('main button:has-text("Advanced")');

    // Set a pinned ref
    const refInput = page.locator("#cb-ref");
    await refInput.clear();
    await refInput.fill("v1.0.0");
    await refInput.blur();

    // Installer command should include the pinned ref
    const commandElement = page.locator("code").filter({ hasText: "curl -fsSL" }).first();
    await expect(commandElement).toContainText('--ref "v1.0.0"');
    await expect(commandElement).toContainText("v1.0.0/install.sh");
  });

  test("should have share link button that copies URL", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Share button should be visible
    const shareBtn = page.locator('button:has-text("Share link")');
    await expect(shareBtn).toBeVisible();

    // Click share button
    await shareBtn.click();

    // Button text should change to "Copied!"
    await expect(page.locator('button:has-text("Copied!")')).toBeVisible();
  });

  test("should have copy buttons for each command", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Should have one copy button per command row (ssh-root, installer,
    // ssh-user, doctor, onboard). The page renders a spinner until it hydrates
    // and unlocks, so poll instead of taking a one-shot count() snapshot. The
    // selector is page-wide: it also matches the "Copy command" buttons on the
    // CommandCards around the panel, so assert a floor rather than an exact count.
    const copyButtons = page.locator('button[aria-label*="Copy"]');
    await expect(copyButtons.first()).toBeVisible({ timeout: TIMEOUTS.LOADING_SPINNER });
    await expect.poll(() => copyButtons.count()).toBeGreaterThanOrEqual(5);
  });

  test("should show checkmark after clicking copy button", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Click the first copy button of the command panel
    const copyBtn = page.getByRole("button", { name: "Copy SSH as root command" });
    await copyBtn.click();

    // Check icon should appear briefly (indicating copied state)
    // The button contains an SVG that changes from Copy to Check
    await expect(copyBtn.locator("svg.text-green")).toBeVisible();
  });

  test("should restore non-sensitive query state and scrub a supplied IP", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding?ip=10.20.30.40&mode=safe&user=admin&ref=v2.0.0");
    await page.waitForLoadState("domcontentloaded");

    // The restored mode/user/ref differ from the verified doctor run, so the
    // final step re-gates to Status Check for that exact command.
    await expect(page).toHaveURL(/\/wizard\/status-check(?:\?|$)/);
    await expect(page).not.toHaveURL(/(?:\?|&)ip=/);
    await expect(
      page.locator("code").filter({ hasText: "admin@192.168.1.100" }).first(),
    ).toBeVisible();

    // Query state is a URL overlay, so continue through the wizard (which
    // carries the search) instead of a bare goto that would drop it.
    await acknowledgeDoctorRun(page, { stay: true });
    await page.click('main button:has-text("Everything looks good!")');
    await expect(page).toHaveURL(/\/wizard\/launch-onboarding(?:\?|$)/);
    const installer = page.locator("code").filter({ hasText: "curl -fsSL" }).first();
    await expect(installer).toContainText("--mode safe");
    await expect(installer).toContainText('--ref "v2.0.0"');
    await expect(page.locator("code").filter({ hasText: "10.20.30.40" })).toHaveCount(0);
  });

  test("should hard-navigate across the privacy zone without retaining router secrets", async ({
    page,
  }) => {
    const consoleErrors: string[] = [];
    page.on("console", (message) => {
      if (message.type() === "error") consoleErrors.push(message.text());
    });
    await page.goto("/?mode=safe");
    await page.waitForLoadState("domcontentloaded");

    const secret = "sk-proj-abcdefghijklmnopqrstuvwxyz012345"; // ubs:ignore[js.security.hardcoded-secrets] Public fabricated query payload exercises redaction; no provider-issued credential.
    // domcontentloaded precedes hydration. Pushing before the privacy guard's
    // layout effect patches History exercises Next's handling of a forged
    // router state (~30% of runs, sometimes a 404 that keeps it), not the guard.
    await page.waitForFunction(() => !String(window.history.pushState).includes("[native code]"));
    await page
      .evaluate((value) => {
        window.history.pushState(
          { __NA: true, renderedSearch: `token=${value}` },
          "",
          `/wizard/launch-onboarding?mode=safe&token=${value}`,
        );
      }, secret)
      .catch(() => {
        // A hard navigation may destroy the evaluation context before it returns.
      });
    // The privacy guard (components/analytics-provider.tsx) answers a
    // zone-crossing pushState with an async window.location.assign() to the
    // scrubbed URL. The pushed URL already matches the destination path, so
    // wait for the secret-free document to commit before inspecting router
    // state; a guard that never scrubs times out here.
    await page.waitForURL((url) => url.pathname.startsWith("/wizard/") && !url.href.includes(secret));
    await page.waitForLoadState("domcontentloaded");

    expect(page.url()).not.toContain(secret);
    expect(await page.evaluate(() => JSON.stringify(window.history.state))).not.toContain(secret);
    expect(consoleErrors.join("\n")).not.toContain("useInsertionEffect");
  });

  test("should load the wizard straight away from a link, without the router fetching it first", async ({
    page,
  }) => {
    let isLeaving = false;
    const fetched: string[] = [];
    page.on("request", (request) => {
      const { pathname, searchParams } = new URL(request.url());
      if (!pathname.startsWith("/wizard/")) return;
      if (request.isNavigationRequest()) isLeaving = true;
      else if (!isLeaving && searchParams.has("_rsc")) fetched.push(request.url());
    });
    await page.goto("/");
    await page.waitForFunction(() => !String(window.history.pushState).includes("[native code]"));

    await page.locator('main a[href="/wizard/os-selection"]').first().click();
    await expect(page).toHaveURL(/\/wizard\/os-selection(?:\?|$)/);
    await expect(page.getByRole("heading", { level: 1 })).toBeVisible();
    expect(isLeaving).toBe(true);
    expect(fetched).toEqual([]);
  });

  test("should route a final-step visit without a stored IP back to Create VPS", async ({
    page,
  }) => {
    // The final step only unlocks for a doctor run bound to a host, so the
    // panel's no-IP entry state is unreachable here. The wizard instead sends
    // the user through Status Check back to the Create VPS IP field (whose
    // validation is covered under "Form Validation - Error States").
    await setupWizardState(page, {
      os: "mac",
      completedSteps: FINAL_STEP_PREREQUISITES,
    });
    await page.goto("/wizard/launch-onboarding");
    await expect(page).toHaveURL(urlPathWithOptionalQuery("/wizard/create-vps"));
    await expect(page.locator("#cb-ip")).toHaveCount(0);
  });

  test("should generate bare SSH destinations for IPv6 addresses", async ({ page }) => {
    await setupWizardState(page, {
      os: "mac",
      ip: "2001:db8::99",
      completedSteps: FINAL_STEP_PREREQUISITES,
    });
    await acknowledgeDoctorRun(page);
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    await expect(page.locator('text="ssh root@2001:db8::99"').first()).toBeVisible();
    await expect(
      page.locator('text="ssh -i ~/.ssh/acfs_ed25519 ubuntu@2001:db8::99"').first(),
    ).toBeVisible();
  });
});

// =============================================================================
// COMMAND BUILDER - Mobile Tests (bd-31ps.4.3)
// =============================================================================
test.describe("Command Builder Panel - Mobile", () => {
  test.beforeEach(async ({ page }) => {
    await page.setViewportSize({ width: 375, height: 667 });
    await setupWizardState(page, {
      os: "mac",
      ip: "192.168.1.100",
      completedSteps: FINAL_STEP_PREREQUISITES,
    });
    await acknowledgeDoctorRun(page);
  });

  test("should display command builder on mobile", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Command builder should be visible on mobile
    await expect(page.locator('text="Your Commands"')).toBeVisible();
  });

  test("should have horizontally scrollable command text", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Code blocks should have overflow-x-auto for scrolling
    const codeBlock = page.locator("code.overflow-x-auto").first();
    await expect(codeBlock).toBeVisible();
  });

  test("should toggle mode on mobile", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    // Toggle to Safe mode
    await page.click('main button:has-text("Safe")');

    // Command should update
    await expect(page.locator("code").filter({ hasText: "--mode safe" }).first()).toBeVisible();
  });

  test("should serialize a selected module profile on mobile", async ({ page }) => {
    await page.goto("/wizard/launch-onboarding");
    await page.waitForLoadState("domcontentloaded");

    const agentsOnlyProfile = page.getByRole("button", { name: "Agents only", exact: true });
    await agentsOnlyProfile.click();
    await expect(agentsOnlyProfile).toHaveAttribute("aria-pressed", "true");

    await expect(page).toHaveURL(/(?:\?|&)profile=agents-only(?:&|$)/);
    await expect(page.locator("code").filter({ hasText: "curl -fsSL" }).first()).toContainText(
      '--profile "agents-only"',
    );
  });
});

test.describe("SSH Login Rehearsal", () => {
  const ip = "10.0.0.50";
  const passwordPrompt = `root@${ip}'s password:`;

  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, { os: "mac", ip, completedSteps: [1, 2, 3, 4, 5] });
    await page.goto("/wizard/ssh-connect");
  });

  test("rehearses the whole first login without ever showing the password", async ({ page }) => {
    const toggle = page.getByRole("button", { name: "Practice this login first" });
    await toggle.click();
    await expect(page.getByRole("button", { name: "Hide the practice terminal" })).toHaveAttribute(
      "aria-expanded",
      "true",
    );
    const log = page.getByRole("log", { name: "Practice terminal output" });

    await page.getByRole("button", { name: "Paste the ssh command" }).click();
    const local = page.getByRole("textbox", { name: "you@laptop ~ %" });
    await expect(local).toHaveValue(`ssh root@${ip}`);
    await local.press("Enter");
    await expect(log).toContainText(`The authenticity of host '${ip} (${ip})'`);

    const hostKey = page.getByRole("textbox", {
      name: "Are you sure you want to continue connecting (yes/no/[fingerprint])?",
    });
    await hostKey.fill("y");
    await hostKey.press("Enter");
    await expect(log).toContainText('SSH needs the whole word "yes"');
    const retry = page.getByRole("textbox", { name: "Please type 'yes', 'no' or the fingerprint:" });
    await retry.fill("yes");
    await retry.press("Enter");

    const password = page.getByLabel(passwordPrompt);
    await expect(password).toHaveAttribute("type", "password");
    await expect(password).toHaveAttribute("autocomplete", "off");
    const typed = "blind-typing-sample";
    await password.fill(typed);
    // Nothing visible as you type, like a real terminal.
    expect(await password.evaluate((el) => getComputedStyle(el).color)).toBe("rgba(0, 0, 0, 0)");
    await page.getByRole("button", { name: "Enter", exact: true }).click();
    await expect(log).toContainText("Welcome to Ubuntu");
    await expect(log).not.toContainText(typed);

    const remote = page.getByRole("textbox", { name: "root@vps-12345:~#" });
    await remote.fill("hostname");
    await remote.press("Enter");
    await expect(log).toContainText("That's the VPS's name, not your laptop's.");
    await remote.fill("exit");
    await remote.press("Enter");
    await expect(log).toContainText(`Connection to ${ip} closed.`);
    await expect(log).toContainText("That's the whole first login.");

    const overflow = await page.evaluate(
      () => document.documentElement.scrollWidth - document.documentElement.clientWidth,
    );
    expect(overflow).toBeLessThanOrEqual(0);
  });

  test("is operable from the keyboard alone", async ({ page }) => {
    const toggle = page.getByRole("button", { name: "Practice this login first" });
    await toggle.focus();
    await page.keyboard.press("Enter");

    const log = page.getByRole("log", { name: "Practice terminal output" });
    await page.keyboard.press("Tab");
    await expect(log).toBeFocused();
    await page.keyboard.press("Tab");
    const local = page.getByRole("textbox", { name: "you@laptop ~ %" });
    await expect(local).toBeFocused();

    await page.keyboard.type(`ssh root@${ip}`);
    await page.keyboard.press("Enter");
    await page.keyboard.type("no");
    await page.keyboard.press("Enter");
    await expect(log).toContainText("Host key verification failed.");
    await expect(local).toBeFocused();
  });
});

test.describe("Installer Output Drill", () => {
  test.beforeEach(async ({ page }) => {
    await setupWizardState(page, {
      os: "mac",
      ip: "10.0.0.50",
      completedSteps: [1, 2, 3, 4, 5, 6, 7, 8],
    });
    await page.goto("/wizard/run-installer");
  });

  test("grades each real installer snippet and locks answers", async ({ page }) => {
    await page.getByRole("button", { name: "Practice reading installer output" }).click();
    const output = page.getByRole("group", { name: "Installer output" });
    const wait = page.getByRole("button", { name: "Keep waiting" });
    const act = page.getByRole("button", { name: "I need to act" });
    const next = page.getByRole("button", { name: /^(Next question|See my result)$/ });

    // Q1 normal progress: right answer.
    await expect(page.getByText("Question 1 of 6")).toBeVisible();
    await expect(output).toContainText("[4/9] Installing CLI tools...");
    await wait.click();
    await expect(page.getByText("Right.", { exact: true })).toBeVisible();
    await expect(wait).toHaveAttribute("aria-pressed", "true");
    await expect(next).toBeFocused();
    // Answers lock once given: announced as disabled, and a forced click is ignored.
    await expect(act).toHaveAttribute("aria-disabled", "true");
    await act.click({ force: true });
    await expect(act).toHaveAttribute("aria-pressed", "false");
    await next.press("Enter");

    // Q2 a continuing warning: wrong answer gets the correction.
    await expect(output).toContainText("⚠ SSH key prompt failed or was skipped; continuing");
    await act.click();
    await expect(page.getByText("Not quite: keep waiting.")).toBeVisible();
    await next.click();

    for (const [snippet, choice] of [
      ["[5/9] Installing language runtimes...", wait],
      ["ACFS Installation Finished With Failures", act],
      ["client_loop: send disconnect: Broken pipe", act],
      ["Connection to 203.0.113.42 closed by remote host.", wait],
    ] as const) {
      await expect(output).toContainText(snippet);
      await choice.click();
      await next.click();
    }

    await expect(page.getByText("You got 4 of 6 right.")).toBeVisible();
    const startOver = page.getByRole("button", { name: "Start over" });
    await expect(startOver).toBeFocused();
    await startOver.click();
    await expect(page.getByText("Question 1 of 6")).toBeVisible();
  });
});
