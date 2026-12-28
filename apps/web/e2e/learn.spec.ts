import { expect, type Page, test } from "@playwright/test";
import { getLessonBySlug, LESSONS } from "../lib/lessons";
import { resolveModuleSelection } from "../lib/moduleSelection";
import { ACFS_RECOMMENDED_UBUNTU } from "../lib/vpsProviders";

async function completeCurrentLesson(page: Page): Promise<void> {
  const dock = page.getByRole("navigation", { name: "Lesson navigation", exact: true });
  const button = await dock.isVisible()
    ? dock.getByRole("button", { name: "Complete", exact: true })
    : page.getByRole("main").getByRole("button", { name: "Mark Complete", exact: true });
  await expect(button).toBeEnabled();
  await button.click();
}

async function continueCompletedLesson(page: Page): Promise<void> {
  const dock = page.getByRole("navigation", { name: "Lesson navigation", exact: true });
  const button = await dock.isVisible()
    ? dock.getByRole("button", { name: "Next", exact: true })
    : page.getByRole("main").getByRole("button", { name: "Next Lesson", exact: true });
  await expect(button).toBeEnabled();
  await button.click();
}

test.describe
  .serial("Learning Hub", () => {
    test("completion controls wait for saved progress hydration", async ({ browser, baseURL }) => {
      const context = await browser.newContext({ javaScriptEnabled: false, baseURL });
      try {
        const page = await context.newPage();
        await page.goto("/learn/welcome");
        await expect(page.getByRole("button", { name: "Mark Complete", exact: true, includeHidden: true })).toBeDisabled();
        await expect(page.getByRole("button", { name: "Complete", exact: true, includeHidden: true })).toBeDisabled();
      } finally {
        await context.close();
      }
    });
    test("local next steps explain their reasons and update for recovery and team goals", async ({ page }) => {
      await page.addInitScript(() => {
        localStorage.setItem("acfs-learning-hub-completed-lessons", "[0,1]");
        localStorage.setItem("agent-flywheel-module-profile", "minimal");
      });
      await page.goto("/learn");
      const steps = page.getByTestId("learning-recommendations");
      await expect(steps).toBeVisible();
      await expect(steps).toHaveAttribute("data-persona", "minimal");
      await expect(steps.getByRole("link").first()).toHaveAttribute("href", "/learn/ssh-basics");
      await expect(steps).toContainText("selected stack");
      const goal = page.getByRole("combobox", { name: "What are you working on?" });
      await goal.selectOption("recover");
      await expect(steps).toHaveAttribute("data-persona", "recovery");
      await expect(steps.getByRole("link").first()).toHaveAttribute("href", "/wizard/status-check");
      await goal.selectOption("swarm");
      await expect(steps).toHaveAttribute("data-persona", "team");
      await expect(steps.getByRole("link").first()).toHaveAttribute("href", "/core-flywheel");
      await expect(steps).toContainText("Agent Mail");
      expect(await page.evaluate(() => localStorage.getItem("acfs-learning-hub-completed-lessons"))).toBe("[0,1]");
      expect(await page.evaluate(() => document.documentElement.scrollWidth <= window.innerWidth)).toBe(true);
      const links = await steps.getByRole("link").evaluateAll((elements) => elements.map((element) => {
        const rect = element.getBoundingClientRect(); return { width: rect.width, height: rect.height };
      }));
      expect(links.every((rect) => rect.width >= 44 && rect.height >= 44)).toBe(true);
    });

    test("local doctor OS warnings drive recovery recommendations and clear on replacement", async ({ page }) => {
      await page.addInitScript(() => {
        localStorage.setItem("agent-flywheel-vps-ip", "203.0.113.7");
        localStorage.setItem("agent-flywheel-ssh-username", "developer");
        localStorage.setItem("agent-flywheel-install-mode", "safe");
        localStorage.setItem("agent-flywheel-module-profile", "minimal");
      });
      const plan = resolveModuleSelection({ profile: "minimal" });
      expect(plan.ok).toBe(true);
      const report = {
        acfs_version: "0.9.0", timestamp: new Date().toISOString(), mode: "safe", deep_mode: false,
        user: "developer", os: { id: "ubuntu", version: ACFS_RECOMMENDED_UBUNTU },
        summary: { pass: plan.included.length, fail: 0, warn: 0, skip: 0 },
        checks: plan.included.map((module) => ({ id: module.id, status: "pass",
          label: "PRIVATE_REPORT_LABEL", details: "PRIVATE_REPORT_DETAIL", fix: null })),
      };
      await page.goto("/learn");
      const steps = page.getByTestId("learning-recommendations");
      await expect(steps).toHaveAttribute("data-persona", "minimal");
      await page.getByText("Diagnose a doctor JSON report locally", { exact: true }).click();
      const input = page.getByLabel("Doctor JSON report (maximum 1 MiB)");
      const upload = async () => input.setInputFiles({
        name: "doctor.json", mimeType: "application/json", buffer: Buffer.from(JSON.stringify(report)),
      });
      await upload();
      await expect(page.getByText("Mapped checks report passes.", { exact: false })).toBeVisible();
      await expect(steps).toHaveAttribute("data-persona", "minimal");
      report.os.version = "24.04";
      await upload();
      await expect(page.getByText("differs from the recommended Ubuntu", { exact: false })).toBeVisible();
      await expect(steps).toHaveAttribute("data-persona", "recovery");
      await expect(steps.getByRole("link").first()).toHaveAttribute("href", "/wizard/status-check");
      report.os.version = ACFS_RECOMMENDED_UBUNTU;
      await upload();
      await expect(page.getByText("Mapped checks report passes.", { exact: false })).toBeVisible();
      await expect(steps).toHaveAttribute("data-persona", "minimal");
      await expect(page.locator("body")).not.toContainText("PRIVATE_REPORT_");
      await page.getByRole("button", { name: "Clear doctor report", exact: true }).click();
      await expect(page.getByText("Report SHA-256:", { exact: false })).toHaveCount(0);
      await expect(steps).toHaveAttribute("data-persona", "minimal");
      expect(await page.evaluate(() => localStorage.getItem("acfs-learning-hub-completed-lessons"))).toBeNull();
    });

    test("clearing progress in another tab resets the current learning recommendations", async ({ page, context }) => {
      await page.addInitScript(() => {
        localStorage.setItem("acfs-learning-hub-completed-lessons", "[0,1]");
      });
      await page.goto("/learn");
      const next = page.getByTestId("learning-recommendations").getByRole("link").first();
      await expect(next).toHaveAttribute("href", "/learn/ssh-basics");
      const other = await context.newPage();
      try {
        await other.goto("/learn");
        await other.evaluate(() => localStorage.clear());
        await expect(next).toHaveAttribute("href", "/learn/welcome");
        await expect(page.getByTestId("learning-recommendations")).toHaveAttribute("data-persona", "getting-started");
      } finally {
        await other.close();
      }
    });

    test("complete lesson progress offers references without an inaccessible next lesson", async ({ page }) => {
      await page.addInitScript(() => {
        localStorage.setItem("acfs-learning-hub-completed-lessons", JSON.stringify(Array.from({ length: 100 }, (_, index) => index)));
      });
      await page.goto("/learn");
      const steps = page.getByTestId("learning-recommendations");
      await expect(steps).toHaveAttribute("data-persona", "all-complete");
      await expect(steps.locator('[data-recommendation-id^="lesson-"]')).toHaveCount(0);
      await expect(steps.getByRole("link")).not.toHaveCount(0);
    });

    test("lesson sidebar follows the narrow and wide viewport layouts", async ({ page }) => {
      await page.addInitScript(() => {
        localStorage.setItem("acfs-learning-hub-completed-lessons", JSON.stringify(Array.from({ length: 50 }, (_, index) => index)));
      });
      await page.setViewportSize({ width: 1024, height: 900 });
      await page.goto("/learn/debugging-agents");
      const sidebar = page.getByTestId("lesson-sidebar");
      await expect(sidebar).toHaveCount(1);
      await expect(sidebar).toBeHidden();
      await page.setViewportSize({ width: 1440, height: 900 });
      await expect(sidebar).toBeVisible();
    });

    test("learn dashboard loads without JS errors", async ({ page }) => {
      const errors: string[] = [];

      // Capture console errors
      page.on("console", (msg) => {
        if (msg.type() === "error") {
          errors.push(`Console: ${msg.text()}`);
        }
      });

      // Capture page errors (uncaught exceptions)
      page.on("pageerror", (error) => {
        errors.push(`Page Error: ${error.message}`);
      });

      await page.goto("/learn");
      await page.waitForLoadState("networkidle");

      // Basic content check - use first() for strict mode compatibility
      await expect(page.locator("h1").first()).toBeVisible();

      // No JS errors should have occurred
      expect(errors).toEqual([]);
    });

    test("lesson page loads without JS errors", async ({ page }) => {
      const errors: string[] = [];

      page.on("console", (msg) => {
        if (msg.type() === "error") {
          errors.push(`Console: ${msg.text()}`);
        }
      });

      page.on("pageerror", (error) => {
        errors.push(`Page Error: ${error.message}`);
      });

      await page.goto("/learn/welcome");
      await page.waitForLoadState("networkidle");

      // Check content loaded - use first() as markdown content may have additional h1 elements
      await expect(page.locator("h1").first()).toBeVisible();

      // No JS errors
      expect(errors).toEqual([]);
    });

    test("desktop lesson sidebar stays visible while the lesson scrolls", async ({
      page,
    }, testInfo) => {
      test.skip(
        testInfo.project.name.startsWith("Mobile"),
        "The lesson sidebar is intentionally hidden on mobile",
      );
      // WebKit's classic scrollbar makes a 1280px window narrower than xl.
      await page.setViewportSize({ width: 1440, height: 900 });

      await page.addInitScript(() => {
        localStorage.setItem(
          "acfs-learning-hub-completed-lessons",
          JSON.stringify(Array.from({ length: 50 }, (_, index) => index)),
        );
      });

      await page.goto("/learn/debugging-agents");
      await page.waitForLoadState("networkidle");

      const sidebar = page.getByTestId("lesson-sidebar");
      await expect(sidebar).toBeVisible();

      await page.evaluate(() => window.scrollTo(0, document.documentElement.scrollHeight));
      await expect.poll(() => page.evaluate(() => window.scrollY)).toBeGreaterThan(0);

      await expect
        .poll(() => sidebar.evaluate((element) => Math.round(element.getBoundingClientRect().top)))
        .toBe(0);
    });

    test("first visit to a deep lesson reveals the current lesson in the sidebar", async ({
      page,
    }, testInfo) => {
      test.skip(
        testInfo.project.name.startsWith("Mobile"),
        "The lesson sidebar is intentionally hidden on mobile",
      );
      await page.setViewportSize({ width: 1440, height: 900 });

      await page.addInitScript(() => {
        localStorage.setItem(
          "acfs-learning-hub-completed-lessons",
          JSON.stringify(Array.from({ length: 49 }, (_, index) => index)),
        );
      });

      await page.goto("/learn/debugging-agents");
      await page.waitForLoadState("networkidle");

      const lessonNav = page.getByRole("navigation", { name: "Lessons" });

      await expect
        .poll(() =>
          lessonNav.evaluate((nav) => {
            const currentLesson = nav.querySelector('[aria-current="page"]');
            if (!currentLesson) return false;
            const navRect = nav.getBoundingClientRect();
            const lessonRect = currentLesson.getBoundingClientRect();
            return lessonRect.top >= navRect.top && lessonRect.bottom <= navRect.bottom;
          }),
        )
        .toBe(true);
    });

    test("desktop lesson sidebar remembers its scroll position between lessons", async ({
      page,
    }, testInfo) => {
      test.skip(
        testInfo.project.name.startsWith("Mobile"),
        "The lesson sidebar is intentionally hidden on mobile",
      );
      await page.setViewportSize({ width: 1440, height: 900 });

      await page.addInitScript(() => {
        localStorage.setItem(
          "acfs-learning-hub-completed-lessons",
          JSON.stringify(Array.from({ length: 50 }, (_, index) => index)),
        );
      });

      await page.goto("/learn/debugging-agents");
      await page.waitForLoadState("networkidle");

      const lessonNav = page.getByRole("navigation", { name: "Lessons" });

      const savedScrollTop = await lessonNav.evaluate((element) => {
        const maxScrollTop = element.scrollHeight - element.clientHeight;
        element.scrollTop = Math.floor(maxScrollTop * 0.65);
        return element.scrollTop;
      });
      expect(savedScrollTop).toBeGreaterThan(0);

      await expect
        .poll(async () => {
          const stored = await page.evaluate(() =>
            Number(sessionStorage.getItem("acfs-learning-hub-sidebar-scroll-top")),
          );
          return Math.abs(stored - savedScrollTop);
        })
        .toBeLessThanOrEqual(2);

      // The shortcut is inert until lesson progress loads; the footer link to the
      // next lesson renders on exactly the condition the shortcut checks.
      await expect(
        page.getByRole("main").locator('a[href="/learn/context-mastery"]', { hasText: "Next" }),
      ).toBeVisible();

      // Navigate to the next lesson via the keyboard shortcut.
      await page.keyboard.press("ArrowRight");
      await expect(page).toHaveURL(/\/learn\/context-mastery$/);

      const restoredNav = page.getByRole("navigation", { name: "Lessons" });
      await expect
        .poll(() =>
          restoredNav.evaluate(
            (element, expected) => Math.abs(element.scrollTop - expected),
            savedScrollTop,
          ),
        )
        .toBeLessThanOrEqual(2);
    });

    test("lesson route server-renders lesson content before progress hydration", async ({
      request,
    }) => {
      const response = await request.get("/learn/welcome");
      expect(response.ok()).toBeTruthy();

      const html = await response.text();
      expect(html).toContain("What You Now Have");
      expect(html).not.toContain("Loading Progress");
    });

    for (const path of ["/learn/no-such-lesson", "/learn/tools/no-such-tool"]) {
      test(`${path} says that the page is missing without waiting for scripts`, async ({ request }) => {
        const response = await request.get(path);
        expect(response.status()).toBe(404);
        expect(await response.text()).toContain("Page not found</h1>");
      });
    }

    test("current lesson does not expose locked next-lesson links before completion", async ({
      page,
    }) => {
      await page.goto("/learn/welcome");
      await page.waitForLoadState("networkidle");

      await expect(page.locator('main a[href="/learn/linux-basics"]')).toHaveCount(0);
      await expect(page.locator('div.fixed a[href="/learn/linux-basics"]')).toHaveCount(0);
    });

    test("reference quick-reference lesson cards are always reachable", async ({ page }) => {
      await page.goto("/learn");
      await page.waitForLoadState("networkidle");

      // Reference lessons (#294) behave like the standalone Command Reference and
      // Glossary tiles: always linked, even for a brand-new visitor who has not
      // completed any earlier lessons. The Quick Reference card plus the All
      // Lessons grid card both render a link, so each href appears twice.
      await expect(page.locator('a[href="/learn/agent-commands"]')).toHaveCount(2);
      await expect(page.locator('a[href="/learn/ntm-palette"]')).toHaveCount(2);
      await expect(page.locator('a[href="/learn/project-bootstrap"]')).toHaveCount(2);
      // The next-action fallback and the existing Quick Reference both link here.
      await expect(page.locator('a[href="/learn/commands"]')).toHaveCount(2);
      await expect(page.locator('a[href="/glossary"]')).toHaveCount(1);
    });

    test("a still-locked lesson ignores the complete shortcut", async ({ page }) => {
      await page.goto("/learn/git-basics");
      await page.waitForLoadState("networkidle");

      await expect(page.getByText("Lesson Locked")).toBeVisible();
      await page.keyboard.press("c");

      const storedLessons = await page.evaluate(() =>
        localStorage.getItem("acfs-learning-hub-completed-lessons"),
      );
      expect(storedLessons).toBeNull();
    });

    test("reference lessons show their content instead of a lock gate", async ({ page }) => {
      await page.goto("/learn/agent-commands");
      await page.waitForLoadState("networkidle");

      // No lock gate, and the actual lesson content renders for a fresh visitor.
      await expect(page.getByText("Lesson Locked")).toHaveCount(0);
      await expect(page.getByRole("heading", { name: "Agent Commands", level: 1 })).toBeVisible();
    });


    test("a fresh visitor can open and copy the guided first-project reference", async ({ page }) => {
      await page.addInitScript(() => {
        Object.defineProperty(navigator, "clipboard", {
          configurable: true,
          value: {
            writeText: async (value: string) => {
              sessionStorage.setItem("project-walkthrough-copy", value);
            },
          },
        });
      });
      await page.goto("/learn");
      await page.getByRole("link", { name: /Create Your First Project/ }).click();
      await expect(page).toHaveURL(/\/learn\/project-bootstrap$/);
      await expect(page.getByText("Lesson Locked")).toHaveCount(0);
      const walkthrough = page.getByTestId("project-bootstrap-walkthrough");
      await expect(walkthrough).toBeVisible();
      await expect(walkthrough).toContainText("Creation writes the tests but does not execute them.");
      await expect(walkthrough).toContainText("The destination must be absent or empty.");
      await expect(walkthrough).toContainText("Python, TypeScript, Rust, or Go");
      await expect(walkthrough).toContainText("Go 1.18 or newer");
      const command = walkthrough.getByRole("button", { name: /Copy command:.*acfs newproj --guided/ });
      await command.click();
      await expect.poll(() => page.evaluate(
        () => sessionStorage.getItem("project-walkthrough-copy"),
      )).toBe("acfs newproj --guided");
      const copiedCommands = await walkthrough.getByRole("button").allTextContents();
      expect(copiedCommands.some((value) => value.includes("sh scripts/check.sh"))).toBe(true);
      expect(copiedCommands.some((value) => value.includes("cat FIRST_AGENT_PROMPT.md"))).toBe(true);
      expect(copiedCommands.some((value) => value.includes(".git/hooks/pre-commit"))).toBe(false);
      expect(copiedCommands.some((value) => value.includes("git add ."))).toBe(false);
      expect(copiedCommands.some((value) => value.includes('git commit -m "test"'))).toBe(false);
      expect(await page.evaluate(() => localStorage.getItem("acfs-learning-hub-completed-lessons")))
        .toBeNull();
    });

    test("a blocked copy says so and selects the command", async ({ page }) => {
      await page.addInitScript(() => {
        Object.defineProperty(navigator, "clipboard", {
          configurable: true,
          value: { writeText: () => Promise.reject(new DOMException("denied", "NotAllowedError")) },
        });
        document.execCommand = () => false;
      });
      await page.goto("/learn/project-bootstrap");
      const command = page
        .getByTestId("project-bootstrap-walkthrough")
        .getByRole("button", { name: /Copy command:.*acfs newproj --guided/ });
      // Under load a click can land before hydration.
      await expect(async () => {
        await command.click();
        await expect(page.getByText("Copying failed. Select the command and copy it by hand.")).toBeVisible({ timeout: 2000 });
      }).toPass({ timeout: 20000 });
      await expect(command).toHaveAccessibleName(/^Copy command:/);
      expect(await page.evaluate(() => String(getSelection()))).toBe("acfs newproj --guided");
    });

    test("a visit from an ad keeps its page and drops the click ID", async ({ page, baseURL }) => {
      // With an IP address for a host, no visit counts.
      const site = new URL(baseURL!);
      if (site.hostname === "127.0.0.1") site.hostname = "localhost";
      const isUncounted = () => page.evaluate(() => "__acfsAnalyticsDocumentTainted" in window);
      await page.addInitScript(() => {
        sessionStorage.setItem("loads", String(Number(sessionStorage.getItem("loads")) + 1));
      });

      await page.goto(new URL("/learn?fbclid=IwAR0123456789abcdefABCDEF0123456789&utm_source=fb", site).href);
      await expect(page).toHaveURL(/\/learn\?utm_source=fb$/);
      await page.waitForLoadState("networkidle");
      expect(await page.evaluate(() => sessionStorage.getItem("loads"))).toBe("1");
      expect(await isUncounted()).toBe(false);

      await page.goto(new URL("/learn?token=secret", site).href);
      await expect(page).toHaveURL(/\/learn$/);
      // This one does load twice, and reading the page in between throws.
      await expect(async () => expect(await isUncounted()).toBe(true)).toPass({ timeout: 10_000 });
    });

    test("the logo of the page you're on takes you to its top", async ({ page }) => {
      await page.goto("/");
      const logo = page.getByRole("link", { name: "Agent Flywheel home" }).first();
      await page.evaluate(() => scrollTo(0, 1500));
      await expect.poll(() => page.evaluate(() => scrollY)).toBeGreaterThan(1000);
      await logo.evaluate((link: HTMLElement) => link.click());
      await expect.poll(() => page.evaluate(() => scrollY)).toBe(0);
    });

    for (const slug of ["project-bootstrap", "agent-commands", "ntm-palette"]) {
      test(`completing the ${slug} reference resumes unfinished learning without inventing progress`, async ({ page }) => {
        const lesson = getLessonBySlug(slug)!;
        await page.goto("/learn/" + slug);
        await expect(page.getByText("Lesson Locked")).toHaveCount(0);
        await completeCurrentLesson(page);
        await expect(page).toHaveURL(/\/learn\/welcome$/);
        expect(await page.evaluate(
          () => JSON.parse(localStorage.getItem("acfs-learning-hub-completed-lessons") ?? "[]"),
        )).toEqual([lesson.id]);
        await expect(page.getByRole("dialog", { name: "Congratulations!", exact: true })).toHaveCount(0);

        // A full revisit must still offer unfinished learning, not claim the whole course is done.
        await page.goto("/learn/" + slug);
        await expect(page.getByText(`You've finished all ${LESSONS.length} lessons.`, { exact: true }))
          .toHaveCount(0);
        await continueCompletedLesson(page);
        await expect(page).toHaveURL(/\/learn\/welcome$/);
        expect(await page.evaluate(
          () => JSON.parse(localStorage.getItem("acfs-learning-hub-completed-lessons") ?? "[]"),
        )).toEqual([lesson.id]);

        await page.goto("/learn/ast-grep");
        await expect(page.getByText("Lesson Locked")).toBeVisible();
        await page.goto("/learn/linux-basics");
        await expect(page.getByText("Lesson Locked")).toBeVisible();
      });
    }

    test("normal sequential completion still opens the next unfinished lesson", async ({ page }) => {
      await page.goto("/learn/welcome");
      await completeCurrentLesson(page);
      await expect(page).toHaveURL(/\/learn\/linux-basics$/);
      expect(await page.evaluate(
        () => JSON.parse(localStorage.getItem("acfs-learning-hub-completed-lessons") ?? "[]"),
      )).toEqual([getLessonBySlug("welcome")!.id]);
    });

    test("the last unfinished reference completes the course even before the final catalogue entry", async ({ page }) => {
      const project = getLessonBySlug("project-bootstrap")!;
      const before = LESSONS.filter((lesson) => lesson.id !== project.id).map((lesson) => lesson.id);
      await page.goto("/learn");
      await page.evaluate(
        (ids) => localStorage.setItem("acfs-learning-hub-completed-lessons", JSON.stringify(ids)),
        before,
      );
      await page.goto("/learn/project-bootstrap");
      await completeCurrentLesson(page);
      const celebration = page.getByRole("dialog", { name: "Congratulations!", exact: true });
      await expect(celebration).toBeVisible();
      await expect(celebration).toContainText("You've completed all lessons!");
      expect(await page.evaluate(
        () => JSON.parse(localStorage.getItem("acfs-learning-hub-completed-lessons") ?? "[]"),
      )).toEqual(LESSONS.map((lesson) => lesson.id));
      await celebration.getByRole("button", { name: "Stay Here", exact: true }).click();
      await page.reload();
      await expect(page).toHaveURL(/\/learn\/project-bootstrap$/);
      const dock = page.getByRole("navigation", { name: "Lesson navigation", exact: true });
      const completed = await dock.isVisible()
        ? dock.getByRole("button", { name: "Done", exact: true })
        : page.getByRole("main").getByRole("button", { name: "All Complete", exact: true });
      await expect(completed).toBeDisabled();
    });

    test("an unsuccessful reference completion keeps its route and progress", async ({ page }) => {
      await page.goto("/learn/project-bootstrap");
      await page.evaluate(() => {
        const original = Storage.prototype.setItem;
        Storage.prototype.setItem = function (this: Storage, key: string, value: string) {
          if (key === "acfs-learning-hub-completed-lessons") throw new Error("storage blocked");
          return original.call(this, key, value);
        };
      });
      await completeCurrentLesson(page);
      await expect(page.getByText(
        "Unable to save lesson progress. Check your browser storage settings and try again.",
        { exact: true },
      )).toBeVisible();
      await expect(page).toHaveURL(/\/learn\/project-bootstrap$/);
      expect(await page.evaluate(() => localStorage.getItem("acfs-learning-hub-completed-lessons")))
        .toBeNull();
      await expect(page.getByRole("dialog", { name: "Congratulations!", exact: true })).toHaveCount(0);
    });

    test("lesson completion fails cleanly when browser storage rejects writes", async ({
      page,
    }) => {
      await page.addInitScript(() => {
        const originalSetItem = Storage.prototype.setItem;
        Object.defineProperty(Storage.prototype, "setItem", {
          configurable: true,
          writable: true,
          value(key: string, value: string) {
            if (key === "acfs-learning-hub-completed-lessons") {
              throw new Error("storage blocked");
            }
            return originalSetItem.call(this, key, value);
          },
        });
      });

      await page.goto("/learn/welcome");
      await page.waitForLoadState("networkidle");

      await page.getByRole("button", { name: "Mark Complete" }).first().click();

      await expect(
        page.getByText(
          "Unable to save lesson progress. Check your browser storage settings and try again.",
        ),
      ).toBeVisible();
      await expect(page).toHaveURL(/\/learn\/welcome$/);

      const storedLessons = await page.evaluate(() =>
        localStorage.getItem("acfs-learning-hub-completed-lessons"),
      );
      expect(storedLessons).toBeNull();
    });

    test("glossary page loads without JS errors", async ({ page }) => {
      const errors: string[] = [];

      page.on("console", (msg) => {
        if (msg.type() === "error") {
          errors.push(`Console: ${msg.text()}`);
        }
      });

      page.on("pageerror", (error) => {
        errors.push(`Page Error: ${error.message}`);
      });

      await page.goto("/learn/glossary");
      await page.waitForLoadState("networkidle");

      await expect(page.locator("h1").first()).toBeVisible();
      expect(errors).toEqual([]);
    });

    test("commands page loads without JS errors", async ({ page }) => {
      const errors: string[] = [];

      page.on("console", (msg) => {
        if (msg.type() === "error") {
          errors.push(`Console: ${msg.text()}`);
        }
      });

      page.on("pageerror", (error) => {
        errors.push(`Page Error: ${error.message}`);
      });

      await page.goto("/learn/commands");
      await page.waitForLoadState("networkidle");

      await expect(page.locator("h1").first()).toBeVisible();
      expect(errors).toEqual([]);
    });

    test("generated command docs prefer internal ACFS tool lessons when available", async ({
      page,
    }) => {
      await page.goto("/learn/commands");
      await page.waitForLoadState("networkidle");

      const rchDocsLink = page.locator('a[href="/learn/tools/rch"]').first();
      const agentMailDocsLink = page.locator('a[href="/learn/tools/agent-mail"]').first();
      const ruDocsLink = page.locator('a[href="/learn/tools/ru"]').first();
      await expect(rchDocsLink).toBeVisible();
      await expect(agentMailDocsLink).toBeVisible();
      await expect(ruDocsLink).toBeVisible();
      await expect(
        page.locator('a[href="https://github.com/Dicklesworthstone/remote_compilation_helper"]'),
      ).toHaveCount(0);
      await expect(
        page.locator('a[href="https://github.com/Dicklesworthstone/mcp_agent_mail"]'),
      ).toHaveCount(0);
      await expect(
        page.locator('a[href="https://github.com/Dicklesworthstone/repo_updater"]'),
      ).toHaveCount(0);
    });

    test("command docs links avoid locked lesson routes", async ({ page }) => {
      await page.goto("/learn/commands");
      await page.waitForLoadState("networkidle");

      await expect(page.locator('a[href="/learn/tools/claude-code"]').first()).toBeVisible();
      await expect(page.locator('a[href="/learn/tools/codex-cli"]').first()).toBeVisible();
      await expect(page.locator('a[href="/learn/tools/antigravity-cli"]').first()).toBeVisible();
      await expect(page.locator('a[href="/learn/tools/gemini-cli"]').first()).toBeVisible();
      await expect(page.locator('a[href="/learn/tools/ntm"]').first()).toBeVisible();
      await expect(page.locator('a[href="/learn/tools/beads"]').first()).toBeVisible();

      await expect(page.locator('a[href="/learn/agent-commands"]')).toHaveCount(0);
      await expect(page.locator('a[href="/learn/ntm-palette"]')).toHaveCount(0);
      await expect(page.locator('a[href="/learn/beads"]')).toHaveCount(0);
      await expect(page.locator('a[href="/learn/bv"]')).toHaveCount(0);
    });

    test("dashboard shortcuts do not override focused interactive controls", async ({ page }) => {
      await page.addInitScript(() => {
        localStorage.setItem("acfs-learning-hub-completed-lessons", JSON.stringify([0, 1]));
      });

      await page.goto("/learn");
      await page.waitForLoadState("networkidle");

      await page.keyboard.press("j");
      await page.keyboard.press("j");

      // The hub renders responsive duplicates of this link (one hidden per breakpoint); use the visible one.
      const continueLink = page
        .locator('a[href="/learn/ssh-basics"]')
        .filter({ visible: true })
        .first();
      await continueLink.focus();
      await page.keyboard.press("Enter");

      await expect(page).toHaveURL(/\/learn\/ssh-basics$/);
    });

    test("the lesson picked with the arrow keys stays on screen", async ({ page }) => {
      await page.addInitScript(() => {
        localStorage.setItem(
          "acfs-learning-hub-completed-lessons",
          JSON.stringify(Array.from({ length: 20 }, (_, index) => index)),
        );
      });
      await page.goto("/learn");
      await page.waitForLoadState("networkidle");

      for (let i = 0; i < 18; i++) await page.keyboard.press("ArrowDown");
      const selected = page.locator("[data-selected]").filter({ visible: true });
      await expect(selected).toHaveCount(1);
      await expect(selected).toBeInViewport({ ratio: 0.95 });
    });

    test("resetting the beads demo stops its autoplay", async ({ page }) => {
      await page.addInitScript(() => {
        localStorage.setItem(
          "acfs-learning-hub-completed-lessons",
          JSON.stringify(Array.from({ length: 20 }, (_, index) => index)),
        );
      });
      await page.goto("/learn/beads");
      await page.waitForLoadState("networkidle");

      const ready = page.getByText("2 issues ready to work on.");
      await ready.scrollIntoViewIfNeeded();
      await page.getByRole("button", { name: "Auto Demo" }).click();
      await expect(page.getByText("$ br dep add bd-3 bd-1")).toBeVisible({ timeout: 10_000 });
      await page.getByRole("button", { name: "Reset", exact: true }).first().click();
      await expect(ready).toBeVisible();
      // The next autoplay steps would have come 2.5 and 5 seconds later.
      await page.waitForTimeout(6000);
      await expect(ready).toBeVisible();
      await expect(page.getByText("$ br update bd-3 --status=in_progress")).toHaveCount(0);
    });

    test("on a phone, rows of tabs scroll sideways instead of printing over each other", async ({ page }) => {
      await page.addInitScript(() => {
        localStorage.setItem(
          "acfs-learning-hub-completed-lessons",
          JSON.stringify(Array.from({ length: 100 }, (_, index) => index)),
        );
      });
      await page.setViewportSize({ width: 390, height: 844 });
      for (const [slug, tab] of [
        ["linux-basics", "Permissions"],
        ["cass", "Solution Mining"],
        ["rust-proxy", "Non-Target: Direct"],
        ["real-world-case-study", "Before / After"],
        ["caut", "Account Switch"],
      ]) {
        await page.goto(`/learn/${slug}`);
        const button = page.getByRole("button", { name: tab, exact: true });
        await expect(button, slug).toBeAttached();
        const tooWide = await button.evaluate((el) =>
          [...(el.parentElement?.children ?? [])]
            .filter((child) => child.scrollWidth > child.clientWidth + 1)
            .map((child) => child.textContent),
        );
        expect(tooWide, slug).toEqual([]);
      }
    });

    test("lesson shortcuts ignore browser modifier combinations", async ({ page }) => {
      const unlockedLessons = JSON.stringify(Array.from({ length: 10 }, (_, index) => index));

      await page.addInitScript((lessons) => {
        localStorage.setItem("acfs-learning-hub-completed-lessons", lessons);
      }, unlockedLessons);

      await page.goto("/learn/keeping-updated");
      await page.waitForLoadState("networkidle");

      await page.keyboard.press("ControlOrMeta+c");

      const storedLessons = await page.evaluate(() =>
        localStorage.getItem("acfs-learning-hub-completed-lessons"),
      );
      expect(storedLessons).toBe(unlockedLessons);
    });
  });
