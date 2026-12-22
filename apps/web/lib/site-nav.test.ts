import { describe, expect, test } from "bun:test";
import { PRIMARY_NAV, SITE_NAV } from "./site-nav";
import { STATIC_ROUTES } from "./site-routes";

const routes = new Set<string>(STATIC_ROUTES);
const mapped = SITE_NAV.flatMap((group) => group.links.map((link) => link.href));

describe("site navigation", () => {
  test("every link points at a real page, once", () => {
    for (const href of [...mapped, ...PRIMARY_NAV.map((link) => link.href)]) {
      expect(routes.has(href), href).toBe(true);
    }
    expect(new Set(mapped).size).toBe(mapped.length);
  });

  test("every page outside the wizard's steps can be reached from the map", () => {
    const unreachable = STATIC_ROUTES.filter(
      (route) => route !== "/" && !route.startsWith("/wizard/") && !mapped.includes(route),
    );
    expect(unreachable).toEqual([]);
  });
});
