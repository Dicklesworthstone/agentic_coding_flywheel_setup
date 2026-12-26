import { describe, expect, test } from "bun:test";
import { readdirSync, readFileSync } from "node:fs";
import { join } from "node:path";
import { fileURLToPath } from "node:url";
import { LEAVE_LOOPS_TO_COMPOSITOR } from "./endlessAnimations";

const WEB = fileURLToPath(new URL("..", import.meta.url));

describe("endless animations", () => {
  test("have no listener for their rounds, and every other listener works as before", () => {
    class Page extends EventTarget {}
    new Function("Node", LEAVE_LOOPS_TO_COMPOSITOR)(Page);
    const page = new Page();
    const heard: string[] = [];
    const listen = (event: Event) => heard.push(event.type);
    for (const type of ["animationstart", "animationiteration", "animationend", "click"]) {
      page.addEventListener(type, listen, true);
      page.addEventListener(type, listen, { once: true });
    }
    for (let i = 0; i < 2; i += 1) {
      for (const type of ["animationstart", "animationiteration", "animationend", "click"]) page.dispatchEvent(new Event(type));
    }
    page.removeEventListener("click", listen, true);
    page.dispatchEvent(new Event("click"));
    const once = ["animationstart", "animationend", "click"];
    expect(heard).toEqual([...once.flatMap((type) => [type, type]), ...once]);
  });

  test("aren't counted by anything on the site", () => {
    const using = ["app", "components", "lib"].flatMap((folder) =>
      readdirSync(join(WEB, folder), { recursive: true, encoding: "utf8" })
        .filter((path) => /\.tsx?$/.test(path) && !path.includes("endlessAnimations"))
        .map((path) => join(folder, path))
        .filter((path) => /onAnimationIteration|["']animationiteration["']/.test(readFileSync(join(WEB, path), "utf8"))),
    );
    expect(using).toEqual([]);
  });
});
