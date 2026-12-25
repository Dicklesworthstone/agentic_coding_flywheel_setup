import { describe, expect, test } from "bun:test";
import { spring } from "framer-motion";
import { Glide } from "./glide";

const FRAME = 1000 / 60;

function glideFrom(start: number, options: Omit<ConstructorParameters<typeof Glide>[1], "write"> = {}) {
  const drawn = [start];
  const glide = new Glide(start, { ...options, write: (value) => drawn.push(value) });
  return { glide, drawn, last: () => drawn[drawn.length - 1] };
}

/** framer-motion's own spring; its velocity is per second. */
const theirs = (from: number, to: number, velocity = 0) =>
  spring({ keyframes: [from, to], stiffness: 200, damping: 25, velocity });

describe("Glide", () => {
  test("takes the path of framer-motion's spring", () => {
    const { glide, last } = glideFrom(0);
    glide.aim(80, 1000);
    for (let i = 1; i < 40; i++) {
      glide.move(1000 + i * FRAME);
      expect(last()).toBeCloseTo(theirs(0, 80).next(Math.round(i * FRAME)).value, 6);
    }
  });

  test("arrives, says so, and stays there", () => {
    const { glide, drawn, last } = glideFrom(0);
    glide.aim(80, 0);
    let frames = 0;
    while (glide.move(++frames * FRAME)) expect(frames).toBeLessThan(200);
    expect(last()).toBe(80);
    const count = drawn.length;
    expect(glide.move(++frames * FRAME)).toBe(false);
    glide.aim(80, frames * FRAME);
    expect(glide.move(++frames * FRAME)).toBe(false);
    expect(drawn).toHaveLength(count);
  });

  for (const standstill of [false, true])
    test(`a new target on the way starts from ${standstill ? "standstill" : "the speed of the last frame"}`, () => {
      const { glide, drawn, last } = glideFrom(0, { standstill });
      glide.aim(80, 0);
      for (let i = 1; i <= 6; i++) glide.move(i * 16);
      const [before, from] = drawn.slice(-2);
      glide.aim(20, 96);
      const path = theirs(from, 20, standstill ? 0 : ((from - before) / 16) * 1000);
      for (let i = 1; i < 20; i++) {
        glide.move(96 + i * 16);
        expect(last()).toBeCloseTo(path.next(i * 16).value, 6);
      }
    });

  test("moves a percentage over a progress of 0 to 100", () => {
    const { glide, last } = glideFrom(100, { percent: true });
    glide.aim(30, 0);
    for (let i = 1; i < 30; i++) {
      glide.move(i * 16);
      expect(last()).toBeCloseTo(100 - 0.7 * theirs(0, 100).next(i * 16).value, 6);
    }
  });

  test("goes straight there when asked to jump", () => {
    const { glide, last } = glideFrom(100, { percent: true, jump: true });
    glide.aim(30, 0);
    expect(glide.move(FRAME)).toBe(false);
    expect(last()).toBe(30);
  });
});
