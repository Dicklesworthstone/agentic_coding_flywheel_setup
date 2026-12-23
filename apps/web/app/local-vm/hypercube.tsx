"use client";

import { useEffect, useRef } from "react";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn, spectrumRgb } from "@/lib/utils";
import styles from "./local-vm.module.css";

/* A cube inside a cube, joined at the corners: a hypercube. Every so often it
   turns through the fourth dimension and the inside one becomes the outside. */

/** Each corner is four bits, one for which side it's on in x, y, z and w. */
const CORNERS = Array.from({ length: 16 }, (_, i) => [1, 2, 4, 8].map((bit) => (i & bit ? 1 : -1)));
const EDGES = CORNERS.flatMap((_, i) => [1, 2, 4, 8].filter((bit) => !(i & bit)).map((bit) => [i, i | bit]));
const FACES = [1, 2, 4, 8].flatMap((a) =>
  [1, 2, 4, 8]
    .filter((b) => b > a)
    .flatMap((b) => CORNERS.map((_, i) => i).filter((i) => !(i & a) && !(i & b)).map((i) => [i, i | a, i | a | b, i | b])),
);
/** Every edge is drawn five times, wide and faint to narrow and bright, so that it glows. */
const STROKES = [[24, 0.022], [16, 0.032], [10, 0.055], [5.5, 0.14], [2.2, 1]];
const LIGHTS = 12;
/** The inside cube starts out cyan to violet, and the outside one violet to amber. */
const COLOURS = CORNERS.map(([x, , , w]) => spectrumRgb(((x + 1) * 0.42 + (w + 1) * 0.58) / 2));

const PITCH = 0.46;
const REST_YAW = 0.62;

interface Point {
  x: number;
  y: number;
  /** 0 at the back to 1 at the front. */
  near: number;
}

/** Where the corners fall on a square running from -1 to 1. */
function pose(turn: number, yaw: number, pitch: number): Point[] {
  const [cosTurn, sinTurn, cosYaw, sinYaw, cosPitch, sinPitch] = [turn, yaw, pitch].flatMap((angle) => [Math.cos(angle), Math.sin(angle)]);
  return CORNERS.map(([x0, y0, z0, w0]) => {
    const x4 = x0 * cosTurn - w0 * sinTurn;
    const w4 = x0 * sinTurn + w0 * cosTurn;
    const shrink = 1.95 / (2.95 - w4);
    const [x, y, z] = [x4 * shrink, y0 * shrink, z0 * shrink];
    const x3 = x * cosYaw + z * sinYaw;
    const z3 = z * cosYaw - x * sinYaw;
    const y3 = y * cosPitch - z3 * sinPitch;
    const depth = z3 * cosPitch + y * sinPitch;
    const near = 5.6 / (5.6 - depth);
    return { x: x3 * near * 0.43, y: y3 * near * 0.43, near: Math.min(Math.max((depth + 1.8) / 3.6, 0), 1) };
  });
}

/** Rests as a cube in a cube, then makes a quarter turn. */
function turnAt(seconds: number): number {
  const cycle = 7.5;
  const part = Math.min(Math.max(((seconds % cycle) / cycle - 0.38) / 0.62, 0), 1);
  return ((Math.floor(seconds / cycle) + part * part * part * (part * (part * 6 - 15) + 10)) * Math.PI) / 2;
}

const REST = pose(0, REST_YAW, PITCH);

/** A gradient, and what it was made from. */
interface Kept {
  from: string;
  start: number;
  end: number;
  style: CanvasGradient | null;
}
const kept = (): Kept => ({ from: "", start: -1, end: -1, style: null });
/** The canvas rounds the alpha in a colour to one of 256 steps. */
const rounded = (alpha: number) => Math.round(Math.min(alpha, 1) * 255);

/** `power` runs from 0, an empty box, to 1, one with a server running in it. */
export function Hypercube({ power, className }: { power: number; className?: string }) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const powerRef = useRef(power);
  const redraw = useRef<() => void>(undefined);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    powerRef.current = power;
    redraw.current?.();
  }, [power]);

  useEffect(() => {
    const canvas = canvasRef.current;
    const ctx = canvas?.getContext("2d");
    if (!canvas || !ctx) return;

    let half = 0;
    let frame = 0;
    let last = 0;
    let seconds = 0;
    let lit = powerRef.current;
    const lean = { x: 0, y: 0, toX: 0, toY: 0 };

    // Making a gradient takes longer than drawing with it, so each one is kept
    // until its colours change. They all run from 0 to 1, and the transform puts
    // them where they belong.
    const faceFills = FACES.map(kept);
    const edgeStrokes = EDGES.map(() => STROKES.map(kept));
    const spots = Array.from({ length: CORNERS.length + LIGHTS }, kept);
    const line = (slot: Kept, from: string, fromAlpha: number, to: string, toAlpha: number) => {
      const [start, end] = [rounded(fromAlpha), rounded(toAlpha)];
      if (!slot.style || slot.start !== start || slot.end !== end) {
        slot.style = ctx.createLinearGradient(0, 0, 1, 0);
        slot.style.addColorStop(0, `rgba(${from}, ${start / 255})`);
        slot.style.addColorStop(1, `rgba(${to}, ${end / 255})`);
        Object.assign(slot, { start, end });
      }
      return slot.style;
    };

    const draw = () => {
      if (half === 0) return;
      const points = pose(turnAt(seconds), REST_YAW + seconds * 0.11 + lean.x, PITCH + lean.y);
      const at = points.map((p) => [p.x * half, p.y * half]);
      const bright = 0.84 + lit * 0.3;
      const middle = canvas.width / 2;
      const scale = middle / half;
      ctx.setTransform(scale, 0, 0, scale, middle, middle);
      ctx.clearRect(-half, -half, half * 2, half * 2);
      ctx.globalCompositeOperation = "lighter";
      ctx.lineCap = "round";
      ctx.lineJoin = "round";

      // The server itself, in the middle.
      const heart = half * (0.34 + lit * 0.3);
      const glow = ctx.createRadialGradient(0, 0, 0, 0, 0, heart);
      glow.addColorStop(0, `rgba(190, 240, 255, ${0.1 + lit * 0.75})`);
      glow.addColorStop(0.25, `rgba(70, 150, 255, ${0.14 + lit * 0.3})`);
      glow.addColorStop(1, "rgba(120, 60, 255, 0)");
      ctx.fillStyle = glow;
      ctx.fillRect(-heart, -heart, heart * 2, heart * 2);

      /** Puts (0, 0) at one corner and (1, 0) at another. */
      const span = ([ax, ay]: number[], [bx, by]: number[]) =>
        ctx.setTransform(scale * (bx - ax), scale * (by - ay), scale * (ay - by), scale * (bx - ax), middle + scale * ax, middle + scale * ay);

      FACES.forEach((face, i) => {
        const [[ax, ay], b, [cx, cy], d] = face.map((corner) => at[corner]);
        const [dx, dy] = [cx - ax, cy - ay];
        const square = dx * dx + dy * dy;
        if (!square) return;
        span([ax, ay], [cx, cy]);
        ctx.beginPath();
        ctx.moveTo(0, 0);
        ctx.lineTo(((b[0] - ax) * dx + (b[1] - ay) * dy) / square, ((b[1] - ay) * dx - (b[0] - ax) * dy) / square);
        ctx.lineTo(1, 0);
        ctx.lineTo(((d[0] - ax) * dx + (d[1] - ay) * dy) / square, ((d[1] - ay) * dx - (d[0] - ax) * dy) / square);
        ctx.closePath();
        ctx.fillStyle = line(faceFills[i], COLOURS[face[0]], 0.085 * bright, COLOURS[face[2]], 0.02 * bright);
        ctx.fill();
      });

      const thick = half / 260;
      EDGES.forEach(([a, b], i) => {
        const near = (points[a].near + points[b].near) / 2;
        const long = Math.hypot(at[b][0] - at[a][0], at[b][1] - at[a][1]);
        if (!long) return;
        span(at[a], at[b]);
        ctx.beginPath();
        ctx.moveTo(0, 0);
        ctx.lineTo(1, 0);
        STROKES.forEach(([width, alpha], j) => {
          const [start, end] = [alpha * bright * (0.42 + points[a].near * 0.58), alpha * bright * (0.42 + points[b].near * 0.58)];
          ctx.strokeStyle = line(edgeStrokes[i][j], COLOURS[a], start, COLOURS[b], end);
          ctx.lineWidth = (width * thick * (0.55 + near * 0.8)) / long;
          ctx.stroke();
        });
      });

      const spot = (slot: Kept, x: number, y: number, radius: number, colour: string, alpha: number) => {
        const [start, end] = [rounded(alpha), rounded(alpha * 0.75)];
        if (!slot.style || slot.from !== colour || slot.start !== start || slot.end !== end) {
          slot.style = ctx.createRadialGradient(0, 0, 0, 0, 0, 1);
          slot.style.addColorStop(0, `rgba(255, 255, 255, ${start / 255})`);
          slot.style.addColorStop(0.2, `rgba(${colour}, ${end / 255})`);
          slot.style.addColorStop(1, `rgba(${colour}, 0)`);
          Object.assign(slot, { from: colour, start, end });
        }
        ctx.setTransform(scale * radius, 0, 0, scale * radius, middle + scale * x, middle + scale * y);
        ctx.fillStyle = slot.style;
        ctx.fillRect(-1, -1, 2, 2);
      };
      points.forEach((p, i) =>
        spot(spots[i], at[i][0], at[i][1], thick * (13 + p.near * 17) * (0.8 + lit * 0.35), COLOURS[i], bright * (0.5 + p.near * 0.5)),
      );
      // Once there's something running in there, light moves along the edges.
      if (lit > 0.02) {
        for (let i = 0; i < LIGHTS; i++) {
          const way = seconds * 0.42 + i * 0.618;
          const [a, b] = EDGES[(i * 7 + Math.floor(way) * 5) % EDGES.length];
          const part = way % 1;
          const x = at[a][0] + (at[b][0] - at[a][0]) * part;
          const y = at[a][1] + (at[b][1] - at[a][1]) * part;
          spot(spots[CORNERS.length + i], x, y, thick * 16, COLOURS[a], lit * Math.sin(part * Math.PI));
        }
      }
    };

    const tick = (now: number) => {
      const step = Math.min((now - last) / 1000, 0.05);
      last = now;
      seconds += step;
      const ease = 1 - Math.exp(-step * 2.6);
      lit += (powerRef.current - lit) * ease;
      lean.x += (lean.toX - lean.x) * ease;
      lean.y += (lean.toY - lean.y) * ease;
      draw();
      frame = requestAnimationFrame(tick);
    };

    let onScreen = false;
    const run = () => {
      cancelAnimationFrame(frame);
      frame = 0;
      if (reducedMotion || !onScreen || document.hidden) return;
      last = performance.now();
      frame = requestAnimationFrame(tick);
    };
    redraw.current = () => {
      if (frame) return;
      lit = powerRef.current;
      draw();
    };

    const resized = new ResizeObserver(() => {
      const size = canvas.clientWidth;
      const density = Math.min(window.devicePixelRatio || 1, 2);
      half = size / 2;
      canvas.width = canvas.height = Math.round(size * density);
      draw();
    });
    const seen = new IntersectionObserver(([entry]) => {
      onScreen = entry.isIntersecting;
      run();
    });
    const point = (event: PointerEvent) => {
      if (event.pointerType !== "mouse") return;
      lean.toX = (event.clientX / window.innerWidth - 0.5) * 0.7;
      lean.toY = (event.clientY / window.innerHeight - 0.5) * 0.4;
    };
    resized.observe(canvas);
    seen.observe(canvas);
    document.addEventListener("visibilitychange", run);
    window.addEventListener("pointermove", point, { passive: true });
    canvas.dataset.drawn = "";

    return () => {
      cancelAnimationFrame(frame);
      resized.disconnect();
      seen.disconnect();
      document.removeEventListener("visibilitychange", run);
      window.removeEventListener("pointermove", point);
      redraw.current = undefined;
    };
  }, [reducedMotion]);

  return (
    <div aria-hidden="true" className={cn(styles.cube, className)}>
      <canvas ref={canvasRef} />
      {/* What it looks like before the canvas takes over. */}
      <svg viewBox="-1 -1 2 2">
        {EDGES.map(([a, b]) => (
          <line
            key={`${a}-${b}`}
            x1={REST[a].x.toFixed(4)}
            y1={REST[a].y.toFixed(4)}
            x2={REST[b].x.toFixed(4)}
            y2={REST[b].y.toFixed(4)}
            stroke={`rgb(${COLOURS[a]})`}
            strokeWidth="0.007"
            strokeLinecap="round"
          />
        ))}
      </svg>
    </div>
  );
}
