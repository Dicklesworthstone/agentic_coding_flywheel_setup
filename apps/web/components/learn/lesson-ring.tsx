"use client";

import { useEffect, useRef } from "react";
import { getLessonRgb, LESSON_MINUTES, LESSONS } from "@/lib/lessons";
import styles from "./learn.module.css";

const COUNT = LESSONS.length;
const STEP = (Math.PI * 2) / COUNT;
const LONGEST = Math.max(...LESSON_MINUTES);
const COLOURS = LESSONS.map((lesson) => getLessonRgb(lesson.id).split(", ").map(Number));

/** Measured in ring radii: how thick a bar is, how wide it is as a share of its slot, how tall the longest lesson stands. */
const DEPTH = 0.07;
const FILL = 0.68;
const TALLEST = 0.66;
/** The camera looks down on the ring from here. */
const TILT = 0.47;
const DISTANCE = 3.6;
/** Radians a second with nothing finished, and with everything finished. */
const SLOW = 0.07;
const FAST = 0.75;

type Point = [number, number];

const INK = [9, 11, 30];
/** A colour part of the way to white and then to ink, as one number, so it's quick to see whether it has changed. */
const mix = (colour: number[], white: number, share: number) =>
  colour.reduce((sum, value, i) => sum * 256 + Math.round((value + (255 - value) * white) * share + INK[i] * (1 - share)), 0);
const hex = (colour: number) => `#${colour.toString(16).padStart(6, "0")}`;
/** The canvas rounds the alpha in a colour to one of 256 steps, but not its own `globalAlpha`. */
const rounded = (alpha: number) => Math.round(alpha * 255) / 255;

/** A bar's glow, blurred once and then stretched to fit whichever bar needs it. */
const GLOW = { width: 96, height: 160, bar: 22, tall: 96, blur: 30 };
const GLOW_HIGH = GLOW.height / GLOW.tall;
function drawGlow(colour: number[]) {
  const canvas = document.createElement("canvas");
  canvas.width = GLOW.width;
  canvas.height = GLOW.height;
  const context = canvas.getContext("2d");
  if (!context) return canvas;
  // The bar itself is drawn out of sight, so only its shadow lands here.
  context.shadowColor = `rgb(${colour.join(" ")})`;
  context.shadowBlur = GLOW.blur;
  context.shadowOffsetX = GLOW.width * 2;
  for (let i = 0; i < 2; i++) {
    context.fillRect((GLOW.width - GLOW.bar) / 2 - GLOW.width * 2, (GLOW.height - GLOW.tall) / 2, GLOW.bar, GLOW.tall);
  }
  return canvas;
}

/**
 * Every lesson as a bar in a ring, as tall as the lesson is long. Finished ones
 * light up, the next one sends up a beam, and the ring turns faster the more
 * are done. The lesson list says all of this in words, so the picture is hidden
 * from screen readers.
 */
export function LessonRing({ completed, next }: { completed: number[]; next: number | undefined }) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const labelRef = useRef<HTMLParagraphElement>(null);
  const progress = useRef({ done: new Set<number>(), next: undefined as number | undefined });
  const redraw = useRef(() => {});

  useEffect(() => {
    progress.current = { done: new Set(completed), next };
    redraw.current();
  }, [completed, next]);

  useEffect(() => {
    const canvas = canvasRef.current;
    const label = labelRef.current;
    const context = canvas?.getContext("2d");
    if (!canvas || !label || !context) return;
    const calm = window.matchMedia("(prefers-reduced-motion: reduce)");
    const font = getComputedStyle(canvas).fontFamily;
    const glows = COLOURS.map(drawGlow);
    // Making a gradient or reading a colour takes as long as drawing with it, so
    // each bar keeps its own until they change. They run from its top, 0, to its foot, 1.
    const skins = COLOURS.map((colour) => {
      const mirror = context.createLinearGradient(0, 1, 0, 1.75);
      mirror.addColorStop(0, `rgb(${colour.join(" ")})`);
      mirror.addColorStop(1, `rgb(${colour.join(" ")} / 0)`);
      return { mirror, track: `rgb(${colour.join(" ")})`, body: mirror, crown: -1, foot: -1, side: "", sideOf: -1, top: "", topOf: -1 };
    });
    let ratio = 1;
    let width = 0;
    let height = 0;
    let turn = Math.PI / 2 - STEP * 3;
    let speed = 0;
    let clock = 0;
    let last = 0;
    let frame = 0;
    let onScreen = false;
    let pointer: Point | null = null;
    let grip: { x: number; at: number; moved: number } | null = null;
    let dragged = false;
    let hovered = -1;
    const lift = new Float32Array(COUNT);
    const glow = new Float32Array(COUNT);
    /** Every bar, from the furthest away to the nearest, and how near each one is. */
    const order = LESSONS.map((_, i) => i);
    const facings = new Float64Array(COUNT);
    /** The corners of every bar's front in pixels, x then y, to find what the pointer is over. */
    const fronts = new Float64Array(COUNT * 8);

    const sin = Math.sin(TILT);
    const cos = Math.cos(TILT);
    /** Ring space (x right, y up, z towards the viewer) to pixels. */
    const project = (x: number, y: number, z: number): Point => {
      const depth = DISTANCE - (z * cos + y * sin);
      const scale = (Math.min(width * 0.44, height * 0.72) * DISTANCE) / depth;
      return [width / 2 + x * scale, height * 0.55 - (y * cos - z * sin) * scale];
    };
    const fill = (style: string | CanvasGradient, [ax, ay]: Point, [bx, by]: Point, [cx, cy]: Point, [dx, dy]: Point) => {
      context.fillStyle = style;
      context.beginPath();
      context.moveTo(ax, ay);
      context.lineTo(bx, by);
      context.lineTo(cx, cy);
      context.lineTo(dx, dy);
      context.closePath();
      context.fill();
    };

    const drawBar = (index: number) => {
      const { done, next: upNext } = progress.current;
      const angle = turn + index * STEP;
      const half = (STEP * FILL) / 2;
      const tall = (LESSON_MINUTES[index] / LONGEST) * TALLEST * (1 + lift[index] * 0.12) + lift[index] * 0.06;
      const lit = Math.max(done.has(index) ? 1 : 0, glow[index]);
      const colour = COLOURS[index];
      const skin = skins[index];
      const outer = 1;
      const inner = 1 - DEPTH;
      const facing = facings[index];
      const near = facing > -0.12 ? outer : inner;
      const far = near === outer ? inner : outer;
      const [leftX, leftZ, rightX, rightZ] = [Math.cos(angle - half), Math.sin(angle - half), Math.cos(angle + half), Math.sin(angle + half)];

      const a = project(leftX * near, 0, leftZ * near);
      const b = project(rightX * near, 0, rightZ * near);
      const c = project(rightX * near, tall, rightZ * near);
      const d = project(leftX * near, tall, leftZ * near);
      fronts.set(a, index * 8);
      fronts.set(b, index * 8 + 2);
      fronts.set(c, index * 8 + 4);
      fronts.set(d, index * 8 + 6);
      const base = (a[1] + b[1]) / 2;
      const crown = (c[1] + d[1]) / 2;
      const high = base - crown;
      // Further away is dimmer, as if the light fell off.
      const shade = 0.7 + 0.3 * ((facing + 1) / 2);

      // From here to the end of the bar, y runs from 0 at its top to 1 at its foot.
      context.setTransform(ratio, 0, 0, ratio * high, 0, ratio * crown);
      const flat = (point: Point): Point => {
        point[1] = (point[1] - crown) / high;
        return point;
      };
      for (const point of [a, b, c, d]) flat(point);

      // Its reflection in the floor.
      context.globalAlpha = rounded((0.1 + lit * 0.34) * shade);
      fill(skin.mirror, a, b, flat(project(rightX * near, -tall * 0.8, rightZ * near)), flat(project(leftX * near, -tall * 0.8, leftZ * near)));

      if (lit > 0.02) {
        const wide = ((Math.abs(b[0] - a[0]) + width * 0.004) * GLOW.width) / GLOW.bar;
        context.globalCompositeOperation = "lighter";
        context.globalAlpha = lit * shade * 0.75;
        context.drawImage(glows[index], (a[0] + c[0] - wide) / 2, (1 - GLOW_HIGH) / 2, wide, GLOW_HIGH);
        context.globalCompositeOperation = "source-over";
      }
      context.globalAlpha = 1;

      const crownOf = mix(colour, 0.26 * lit, (0.66 + lit * 0.34) * shade);
      const footOf = mix(colour, 0, (0.2 + lit * 0.62) * shade);
      if (skin.crown !== crownOf || skin.foot !== footOf) {
        skin.crown = crownOf;
        skin.foot = footOf;
        skin.body = context.createLinearGradient(0, 0, 0, 1);
        skin.body.addColorStop(0, hex(crownOf));
        skin.body.addColorStop(1, hex(footOf));
      }
      const sideOf = mix(colour, 0, (0.18 + lit * 0.42) * shade);
      if (skin.sideOf !== sideOf) {
        skin.sideOf = sideOf;
        skin.side = hex(sideOf);
      }
      const topOf = mix(colour, 0.45, (0.75 + lit * 0.25) * shade);
      if (skin.topOf !== topOf) {
        skin.topOf = topOf;
        skin.top = hex(topOf);
      }
      const backC = flat(project(rightX * far, tall, rightZ * far));
      const backD = flat(project(leftX * far, tall, leftZ * far));
      // The side you can see is the one turned towards the middle of the picture.
      if (Math.cos(angle) > 0 === facing > 0) fill(skin.side, b, flat(project(rightX * far, 0, rightZ * far)), backC, c);
      else fill(skin.side, a, flat(project(leftX * far, 0, leftZ * far)), backD, d);
      fill(skin.body, a, b, c, d);
      fill(skin.top, d, c, backC, backD);

      if (index === upNext) {
        context.setTransform(ratio, 0, 0, ratio, 0, 0);
        const [x, y] = project(Math.cos(angle) * (1 - DEPTH / 2), tall, Math.sin(angle) * (1 - DEPTH / 2));
        const beat = 0.8 + 0.2 * Math.sin(clock * 2.4);
        // Shorter at the front, where it would run through the count.
        const reach = Math.min(height * (0.34 - 0.25 * Math.max(facing, 0)), y);
        const wide = Math.abs(b[0] - a[0]) / 2 + 1;
        const beam = context.createLinearGradient(0, y, 0, y - reach);
        beam.addColorStop(0, `rgb(255 255 255 / ${0.95 * beat})`);
        beam.addColorStop(0.2, `rgb(${colour.join(" ")} / ${0.55 * beat})`);
        beam.addColorStop(1, `rgb(${colour.join(" ")} / 0)`);
        const flare = context.createRadialGradient(x, y, 0, x, y, wide * 6);
        flare.addColorStop(0, `rgb(255 255 255 / ${0.85 * beat})`);
        flare.addColorStop(0.18, `rgb(${colour.join(" ")} / ${0.5 * beat})`);
        flare.addColorStop(1, `rgb(${colour.join(" ")} / 0)`);
        context.globalCompositeOperation = "lighter";
        context.fillStyle = beam;
        context.fillRect(x - wide / 2, y - reach, wide, reach);
        context.fillStyle = flare;
        context.fillRect(x - wide * 6, y - wide * 6, wide * 12, wide * 12);
        context.globalCompositeOperation = "source-over";
      }
    };

    const track = Array.from({ length: COUNT + 1 }, () => ({ at: [0, 0] as Point, near: 0 }));
    /** A lit track on the floor, just outside the bars. */
    const drawTrack = () => {
      context.globalCompositeOperation = "lighter";
      for (let i = 0; i <= COUNT; i++) {
        const from = turn + (i - 0.5) * STEP;
        const z = Math.sin(from);
        track[i].at = project(Math.cos(from) * 1.09, 0, z * 1.09);
        track[i].near = 0.62 + 0.38 * z;
      }
      for (const [reach, strength] of [[0.03, 0.06], [0.014, 0.12], [0.004, 0.8]]) {
        context.lineWidth = Math.max(width * reach, 1.2);
        for (let i = 0; i < COUNT; i++) {
          const { at: from, near } = track[i];
          const to = track[i + 1].at;
          context.strokeStyle = skins[i].track;
          context.globalAlpha = rounded(strength * near);
          context.beginPath();
          context.moveTo(from[0], from[1]);
          context.lineTo(to[0], to[1]);
          context.stroke();
        }
      }
      context.globalAlpha = 1;
      context.globalCompositeOperation = "source-over";
    };

    const draw = () => {
      if (!width) return;
      context.setTransform(ratio, 0, 0, ratio, 0, 0);
      context.clearRect(0, 0, width, height);
      drawTrack();
      for (let i = 0; i < COUNT; i++) facings[i] = Math.sin(turn + i * STEP);
      // Hardly ever out of order by more than a place, so this is quick.
      order.sort((a, b) => facings[a] - facings[b]);
      const middle = order.findIndex((i) => facings[i] > 0);
      for (let i = 0; i < middle; i++) drawBar(order[i]);

      // The count stands inside the ring, high enough that only the longest
      // lessons pass in front of it. A little lower, and the common ones would
      // cover its last line for more than half of every turn.
      const size = Math.min(width * 0.17, height * 0.3);
      const [x, y] = project(0, 0.12, 0.02);
      context.setTransform(ratio, 0, 0, ratio, 0, 0);
      context.textAlign = "center";
      context.fillStyle = "#fff";
      context.font = `800 ${size}px ${font}`;
      context.letterSpacing = `${-size * 0.08}px`;
      context.fillText(String(progress.current.done.size), x - size * 0.04, y);
      context.letterSpacing = "0px";
      context.fillStyle = "#c6d0ec";
      context.font = `600 ${Math.max(size * 0.19, 13)}px ${font}`;
      context.fillText(`of ${COUNT} done`, x, y + size * 0.3);

      for (let i = middle; i < COUNT; i++) drawBar(order[i]);
    };

    /** The nearest bar under a point, or -1. */
    const find = ([x, y]: Point) =>
      order.findLast((index) => {
        // Inside if the point is on the same side of all four edges.
        let left = 0;
        for (let i = 0; i < 8; i += 2) {
          const [fromX, fromY] = [fronts[index * 8 + i], fronts[index * 8 + i + 1]];
          const [toX, toY] = [fronts[index * 8 + ((i + 2) % 8)], fronts[index * 8 + ((i + 3) % 8)]];
          left += Math.sign((toX - fromX) * (y - fromY) - (toY - fromY) * (x - fromX));
        }
        return Math.abs(left) === 4;
      }) ?? -1;

    const name = () => {
      const found = pointer && !grip ? find(pointer) : -1;
      if (found !== hovered) {
        hovered = found;
        canvas.style.cursor = found < 0 ? "grab" : "pointer";
        if (found >= 0) label.textContent = `${found + 1}. ${LESSONS[found].title}, ${LESSONS[found].duration}`;
        label.dataset.shown = String(found >= 0);
      }
    };

    const tick = (now: number) => {
      const seconds = Math.min((now - last) / 1000, 0.05);
      last = now;
      clock += seconds;
      name();
      const { done } = progress.current;
      if (!grip) {
        const target = hovered >= 0 ? 0 : SLOW + (FAST - SLOW) * (done.size / COUNT) ** 1.4;
        speed += (target - speed) * (1 - Math.exp(-seconds * 2.4));
        turn += speed * seconds;
      }
      // A pulse of light runs round the ring, to show what a finished one looks like.
      const pulse = (clock * 11) % (COUNT + 26);
      for (let i = 0; i < COUNT; i++) {
        const behind = pulse - i;
        glow[i] = behind > 0 && behind < 14 ? 0.75 * (1 - behind / 14) ** 1.6 : 0;
        lift[i] += ((i === hovered ? 1 : 0) - lift[i]) * (1 - Math.exp(-seconds * 12));
      }
      draw();
      frame = requestAnimationFrame(tick);
    };
    const start = () => {
      if (frame || !onScreen || calm.matches) return;
      last = performance.now();
      frame = requestAnimationFrame(tick);
    };
    const stop = () => {
      cancelAnimationFrame(frame);
      frame = 0;
    };
    /** Without motion it is drawn once, and again whenever something changes. */
    const still = () => {
      if (frame) return;
      glow.fill(0);
      draw();
    };

    const resize = new ResizeObserver(([entry]) => {
      width = entry.contentRect.width;
      height = entry.contentRect.height;
      ratio = Math.min(window.devicePixelRatio, 2);
      canvas.width = Math.round(width * ratio);
      canvas.height = Math.round(height * ratio);
      still();
    });
    resize.observe(canvas);
    const seen = new IntersectionObserver(([entry]) => {
      onScreen = entry.isIntersecting;
      if (onScreen) start();
      else stop();
    });
    seen.observe(canvas);
    // In the next frame, because by then the ring may have started, and draws itself.
    redraw.current = () => requestAnimationFrame(still);
    void document.fonts.ready.then(() => redraw.current());

    const onCalm = () => {
      stop();
      still();
      start();
    };
    const onMove = (event: PointerEvent) => {
      if (event.pointerType !== "mouse") return;
      const box = canvas.getBoundingClientRect();
      pointer = [event.clientX - box.left, event.clientY - box.top];
      if (grip) {
        const by = grip.x - event.clientX;
        const radians = by / (width * 0.43);
        speed = speed * 0.6 + (radians / Math.max((event.timeStamp - grip.at) / 1000, 0.001)) * 0.4;
        turn += radians;
        grip = { x: event.clientX, at: event.timeStamp, moved: grip.moved + Math.abs(by) };
      }
      if (!frame) {
        name();
        draw();
      }
    };
    const onLeave = () => {
      pointer = null;
      if (!frame) name();
    };
    // A finger scrolls the page; a mouse can spin the ring.
    const onDown = (event: PointerEvent) => {
      if (event.pointerType !== "mouse" || event.button !== 0) return;
      canvas.setPointerCapture(event.pointerId);
      grip = { x: event.clientX, at: event.timeStamp, moved: 0 };
      dragged = false;
      speed = 0;
    };
    const onUp = (event: PointerEvent) => {
      if (!grip) return;
      if (event.timeStamp - grip.at > 80) speed = 0;
      speed = Math.max(-6, Math.min(6, speed));
      dragged = grip.moved > 6;
      grip = null;
    };
    // A bar takes you to its lesson in the list below. The end of a drag doesn't.
    const onClick = (event: MouseEvent) => {
      if (dragged) return;
      const box = canvas.getBoundingClientRect();
      const found = find([event.clientX - box.left, event.clientY - box.top]);
      if (found >= 0) document.getElementById(`lesson-${LESSONS[found].slug}`)?.focus();
    };
    canvas.addEventListener("pointermove", onMove);
    canvas.addEventListener("pointerleave", onLeave);
    canvas.addEventListener("pointerdown", onDown);
    canvas.addEventListener("pointerup", onUp);
    canvas.addEventListener("pointercancel", onUp);
    canvas.addEventListener("click", onClick);
    calm.addEventListener("change", onCalm);
    return () => {
      stop();
      redraw.current = () => {};
      resize.disconnect();
      seen.disconnect();
      canvas.removeEventListener("pointermove", onMove);
      canvas.removeEventListener("pointerleave", onLeave);
      canvas.removeEventListener("pointerdown", onDown);
      canvas.removeEventListener("pointerup", onUp);
      canvas.removeEventListener("pointercancel", onUp);
      canvas.removeEventListener("click", onClick);
      calm.removeEventListener("change", onCalm);
    };
  }, []);

  return (
    <div className={styles.ring} aria-hidden="true">
      <canvas ref={canvasRef} />
      <p ref={labelRef} />
    </div>
  );
}
