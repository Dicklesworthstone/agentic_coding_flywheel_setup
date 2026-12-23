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
  return CORNERS.map(([x0, y0, z0, w0]) => {
    const x4 = x0 * Math.cos(turn) - w0 * Math.sin(turn);
    const w4 = x0 * Math.sin(turn) + w0 * Math.cos(turn);
    const shrink = 1.95 / (2.95 - w4);
    const [x, y, z] = [x4 * shrink, y0 * shrink, z0 * shrink];
    const x3 = x * Math.cos(yaw) + z * Math.sin(yaw);
    const z3 = z * Math.cos(yaw) - x * Math.sin(yaw);
    const y3 = y * Math.cos(pitch) - z3 * Math.sin(pitch);
    const depth = z3 * Math.cos(pitch) + y * Math.sin(pitch);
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

    const draw = () => {
      if (half === 0) return;
      const points = pose(turnAt(seconds), REST_YAW + seconds * 0.11 + lean.x, PITCH + lean.y);
      const at = points.map((p) => [p.x * half, p.y * half]);
      const bright = 0.84 + lit * 0.3;
      ctx.setTransform(canvas.width / 2 / half, 0, 0, canvas.height / 2 / half, canvas.width / 2, canvas.height / 2);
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

      for (const face of FACES) {
        ctx.beginPath();
        for (const corner of face) ctx.lineTo(at[corner][0], at[corner][1]);
        ctx.closePath();
        const fill = ctx.createLinearGradient(at[face[0]][0], at[face[0]][1], at[face[2]][0], at[face[2]][1]);
        fill.addColorStop(0, `rgba(${COLOURS[face[0]]}, ${0.085 * bright})`);
        fill.addColorStop(1, `rgba(${COLOURS[face[2]]}, ${0.02 * bright})`);
        ctx.fillStyle = fill;
        ctx.fill();
      }

      const thick = half / 260;
      for (const [a, b] of EDGES) {
        const near = (points[a].near + points[b].near) / 2;
        for (const [width, alpha] of [[24, 0.022], [16, 0.032], [10, 0.055], [5.5, 0.14], [2.2, 1]]) {
          const stroke = ctx.createLinearGradient(at[a][0], at[a][1], at[b][0], at[b][1]);
          stroke.addColorStop(0, `rgba(${COLOURS[a]}, ${alpha * bright * (0.42 + points[a].near * 0.58)})`);
          stroke.addColorStop(1, `rgba(${COLOURS[b]}, ${alpha * bright * (0.42 + points[b].near * 0.58)})`);
          ctx.strokeStyle = stroke;
          ctx.lineWidth = width * thick * (0.55 + near * 0.8);
          ctx.beginPath();
          ctx.moveTo(at[a][0], at[a][1]);
          ctx.lineTo(at[b][0], at[b][1]);
          ctx.stroke();
        }
      }

      const spot = (x: number, y: number, radius: number, colour: string, alpha: number) => {
        const light = ctx.createRadialGradient(x, y, 0, x, y, radius);
        light.addColorStop(0, `rgba(255, 255, 255, ${alpha})`);
        light.addColorStop(0.2, `rgba(${colour}, ${alpha * 0.75})`);
        light.addColorStop(1, `rgba(${colour}, 0)`);
        ctx.fillStyle = light;
        ctx.fillRect(x - radius, y - radius, radius * 2, radius * 2);
      };
      points.forEach((p, i) => spot(at[i][0], at[i][1], thick * (13 + p.near * 17) * (0.8 + lit * 0.35), COLOURS[i], bright * (0.5 + p.near * 0.5)));
      // Once there's something running in there, light moves along the edges.
      if (lit > 0.02) {
        for (let i = 0; i < 12; i++) {
          const way = seconds * 0.42 + i * 0.618;
          const [a, b] = EDGES[(i * 7 + Math.floor(way) * 5) % EDGES.length];
          const part = way % 1;
          const x = at[a][0] + (at[b][0] - at[a][0]) * part;
          const y = at[a][1] + (at[b][1] - at[a][1]) * part;
          spot(x, y, thick * 16, COLOURS[a], lit * Math.sin(part * Math.PI));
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
