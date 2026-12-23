"use client";

import { useEffect, useRef } from "react";
import { getLessonRgb, LESSONS } from "@/lib/lessons";
import styles from "./learn.module.css";

const COUNT = LESSONS.length;
const STEP = (Math.PI * 2) / COUNT;
const MINUTES = LESSONS.map((lesson) => Number.parseInt(lesson.duration, 10));
const LONGEST = Math.max(...MINUTES);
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

const mix = (colour: number[], other: number[], share: number) =>
  `rgb(${colour.map((value, i) => Math.round(value * share + other[i] * (1 - share))).join(" ")})`;
const INK = [9, 11, 30];

/** A bar's glow, blurred once and then stretched to fit whichever bar needs it. */
const GLOW = { width: 96, height: 160, bar: 22, tall: 96, blur: 30 };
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
    let shapes: { index: number; path: Path2D }[] = [];

    const sin = Math.sin(TILT);
    const cos = Math.cos(TILT);
    /** Ring space (x right, y up, z towards the viewer) to pixels. */
    const project = (x: number, y: number, z: number): Point => {
      const depth = DISTANCE - (z * cos + y * sin);
      const scale = (Math.min(width * 0.44, height * 0.72) * DISTANCE) / depth;
      return [width / 2 + x * scale, height * 0.55 - (y * cos - z * sin) * scale];
    };
    const face = (points: Point[]) => {
      const path = new Path2D();
      points.forEach(([x, y], i) => (i ? path.lineTo(x, y) : path.moveTo(x, y)));
      path.closePath();
      return path;
    };

    const drawBar = (index: number) => {
      const { done, next: upNext } = progress.current;
      const angle = turn + index * STEP;
      const half = (STEP * FILL) / 2;
      const tall = (MINUTES[index] / LONGEST) * TALLEST * (1 + lift[index] * 0.12) + lift[index] * 0.06;
      const lit = Math.max(done.has(index) ? 1 : 0, glow[index]);
      const colour = COLOURS[index];
      const outer = 1;
      const inner = 1 - DEPTH;
      const corner = (radius: number, side: number, y: number) =>
        project(Math.cos(angle + side) * radius, y, Math.sin(angle + side) * radius);

      const facing = Math.sin(angle);
      const near = facing > -0.12 ? outer : inner;
      const front = [corner(near, -half, 0), corner(near, half, 0), corner(near, half, tall), corner(near, -half, tall)];
      // The side you can see is the one turned towards the middle of the picture.
      const seen = Math.cos(angle) > 0 === facing > 0 ? half : -half;
      const side = [corner(outer, seen, 0), corner(inner, seen, 0), corner(inner, seen, tall), corner(outer, seen, tall)];
      const top = [corner(outer, -half, tall), corner(outer, half, tall), corner(inner, half, tall), corner(inner, -half, tall)];
      const base = (front[0][1] + front[1][1]) / 2;
      const crown = (front[2][1] + front[3][1]) / 2;
      // Further away is dimmer, as if the light fell off.
      const shade = 0.7 + 0.3 * ((facing + 1) / 2);

      // Its reflection in the floor.
      const mirror = context.createLinearGradient(0, base, 0, base + (base - crown) * 0.75);
      mirror.addColorStop(0, `rgb(${colour.join(" ")} / ${(0.1 + lit * 0.34) * shade})`);
      mirror.addColorStop(1, `rgb(${colour.join(" ")} / 0)`);
      context.fillStyle = mirror;
      context.fill(face([front[0], front[1], corner(near, half, -tall * 0.8), corner(near, -half, -tall * 0.8)]));

      if (lit > 0.02) {
        const wide = ((Math.abs(front[1][0] - front[0][0]) + width * 0.004) * GLOW.width) / GLOW.bar;
        const high = ((base - crown) * GLOW.height) / GLOW.tall;
        context.globalCompositeOperation = "lighter";
        context.globalAlpha = lit * shade * 0.75;
        context.drawImage(glows[index], (front[0][0] + front[2][0] - wide) / 2, (base + crown - high) / 2, wide, high);
        context.globalAlpha = 1;
        context.globalCompositeOperation = "source-over";
      }

      const body = context.createLinearGradient(0, crown, 0, base);
      body.addColorStop(0, mix(colour.map((value) => value + (255 - value) * 0.26 * lit), INK, (0.66 + lit * 0.34) * shade));
      body.addColorStop(1, mix(colour, INK, (0.2 + lit * 0.62) * shade));
      context.fillStyle = mix(colour, INK, (0.18 + lit * 0.42) * shade);
      context.fill(face(side));
      context.fillStyle = body;
      const path = face(front);
      context.fill(path);
      context.fillStyle = mix(colour.map((value) => value + (255 - value) * 0.45), INK, (0.75 + lit * 0.25) * shade);
      context.fill(face(top));
      shapes.push({ index, path });

      if (index === upNext) {
        const [x, y] = project(Math.cos(angle) * (1 - DEPTH / 2), tall, Math.sin(angle) * (1 - DEPTH / 2));
        const beat = 0.8 + 0.2 * Math.sin(clock * 2.4);
        // Shorter at the front, where it would run through the count.
        const reach = Math.min(height * (0.34 - 0.25 * Math.max(facing, 0)), y);
        const wide = Math.abs(front[1][0] - front[0][0]) / 2 + 1;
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

    /** A lit track on the floor, just outside the bars. */
    const drawTrack = () => {
      context.globalCompositeOperation = "lighter";
      for (const [reach, strength] of [[0.03, 0.06], [0.014, 0.12], [0.004, 0.8]]) {
        context.lineWidth = Math.max(width * reach, 1.2);
        for (let i = 0; i < COUNT; i++) {
          const from = turn + (i - 0.5) * STEP;
          context.strokeStyle = `rgb(${COLOURS[i].join(" ")} / ${strength * (0.62 + 0.38 * Math.sin(from))})`;
          context.beginPath();
          context.moveTo(...project(Math.cos(from) * 1.09, 0, Math.sin(from) * 1.09));
          context.lineTo(...project(Math.cos(from + STEP) * 1.09, 0, Math.sin(from + STEP) * 1.09));
          context.stroke();
        }
      }
      context.globalCompositeOperation = "source-over";
    };

    const draw = () => {
      if (!width) return;
      context.clearRect(0, 0, width, height);
      shapes = [];
      drawTrack();
      const order = LESSONS.map((_, i) => i).sort((a, b) => Math.sin(turn + a * STEP) - Math.sin(turn + b * STEP));
      const middle = order.findIndex((i) => Math.sin(turn + i * STEP) > 0);
      order.slice(0, middle).forEach(drawBar);

      // The count stands inside the ring, so the nearest bars pass in front of it.
      const size = Math.min(width * 0.17, height * 0.3);
      const [x, y] = project(0, 0.02, 0.02);
      context.textAlign = "center";
      context.fillStyle = "#fff";
      context.font = `800 ${size}px ${font}`;
      context.letterSpacing = `${-size * 0.08}px`;
      context.fillText(String(progress.current.done.size), x - size * 0.04, y);
      context.letterSpacing = "0px";
      context.fillStyle = "#c6d0ec";
      context.font = `600 ${Math.max(size * 0.19, 13)}px ${font}`;
      context.fillText(`of ${COUNT} done`, x, y + size * 0.3);

      order.slice(middle).forEach(drawBar);
    };

    /** The nearest bar under a point, or -1. */
    const find = ([x, y]: Point) => {
      const ratio = canvas.width / width;
      return shapes.findLast(({ path }) => context.isPointInPath(path, x * ratio, y * ratio))?.index ?? -1;
    };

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
      const ratio = Math.min(window.devicePixelRatio, 2);
      canvas.width = Math.round(width * ratio);
      canvas.height = Math.round(height * ratio);
      context.setTransform(ratio, 0, 0, ratio, 0, 0);
      still();
    });
    resize.observe(canvas);
    const seen = new IntersectionObserver(([entry]) => {
      onScreen = entry.isIntersecting;
      if (onScreen) start();
      else stop();
    });
    seen.observe(canvas);
    redraw.current = still;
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
