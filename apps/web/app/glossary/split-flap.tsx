"use client";

import { useEffect, useRef } from "react";
import { spectrumRgb } from "@/lib/utils";
import styles from "./glossary.module.css";

/** What a flap shows: a letter and its colour ("S|25, 223, 232"), a tile of one colour ("|25, 223, 232"), or nothing (""). */
type Face = string;

interface Flap {
  now: Face;
  next: Face;
  target: Face;
  /** How far the flap has fallen, 0 to 1. */
  at: number;
  /** Flips still to go, counting this one. */
  left: number;
  /** Seconds until it starts. */
  wait: number;
}

const COLUMNS = 18;
const ROWS = 7;
/** Seconds for one flip. */
const FLIP = 0.075;
const LETTERS = "ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789";
const WHITE = "240, 243, 255";
const TILES = Array.from({ length: COLUMNS }, (_, i) => `|${spectrumRgb(i / (COLUMNS - 1))}`);

function wrap(text: string): string[] {
  const lines: string[] = [];
  for (const word of text.toUpperCase().split(" ")) {
    const last = lines.length - 1;
    if (last >= 0 && lines[last].length + 1 + word.length <= COLUMNS) lines[last] += ` ${word}`;
    else lines.push(word);
  }
  return lines;
}

/** The term, with coloured tiles filling its line, then what it means. */
function layOut(term: string, meaning: string, rgb: string): Face[] {
  const faces: Face[] = Array(COLUMNS * ROWS).fill("");
  const put = (line: string, row: number, colour: string) => {
    [...line.slice(0, COLUMNS)].forEach((letter, i) => {
      if (letter !== " ") faces[row * COLUMNS + i] = `${letter}|${colour}`;
    });
  };
  const top = wrap(term);
  top.forEach((line, row) => {
    put(line, row, rgb);
    for (let i = line.length + 1; i < COLUMNS; i++) faces[row * COLUMNS + i] = TILES[i];
  });
  const lines = wrap(meaning);
  const start = top.length + (top.length + lines.length < ROWS ? 1 : 0);
  const room = ROWS - start;
  lines.slice(0, room).forEach((line, i) => {
    const cut = i === room - 1 && lines.length > room;
    put(cut ? `${line.slice(0, COLUMNS - 1)}…` : line, start + i, WHITE);
  });
  return faces;
}

const pick = <T,>(from: ArrayLike<T>) => from[Math.floor(Math.random() * from.length)];

/** Something to flip past on the way to `face`. */
function between(face: Face): Face {
  return Math.random() < 0.3 ? pick(TILES) : `${pick(LETTERS)}|${face.split("|")[1] ?? WHITE}`;
}

/**
 * A split-flap board, like the ones that used to show departures. Give it another
 * term and it flips over to it. It's a picture of words that are all on the page
 * as text, so it's hidden from screen readers.
 */
export function SplitFlap({ term, meaning, rgb, quick }: { term: string; meaning: string; rgb: string; quick: boolean }) {
  const canvasRef = useRef<HTMLCanvasElement>(null);
  const show = useRef<(faces: Face[], quick: boolean) => void>(() => {});

  useEffect(() => {
    const canvas = canvasRef.current;
    const context = canvas?.getContext("2d");
    if (!canvas || !context) return;
    const calm = window.matchMedia("(prefers-reduced-motion: reduce)");
    const font = getComputedStyle(canvas).fontFamily;
    const flaps = Array.from({ length: COLUMNS * ROWS }, (): Flap => ({ now: "", next: "", target: "", at: 0, left: 0, wait: 0 }));
    const sprites = new Map<Face, HTMLCanvasElement>();
    let wide = 0;
    let tall = 0;
    let gap = 0;
    let frame = 0;
    let last = 0;

    const sprite = (face: Face) => {
      const ready = sprites.get(face);
      if (ready) return ready;
      const made = document.createElement("canvas");
      made.width = wide;
      made.height = tall;
      const pen = made.getContext("2d")!;
      const [letter, rgb] = face.split("|");
      const body = pen.createLinearGradient(0, 0, 0, tall);
      if (rgb && !letter) {
        body.addColorStop(0, `color-mix(in srgb, rgb(${rgb}) 78%, #fff)`);
        body.addColorStop(0.5, `rgb(${rgb})`);
        body.addColorStop(0.5, `color-mix(in srgb, rgb(${rgb}) 82%, #05060f)`);
        body.addColorStop(1, `color-mix(in srgb, rgb(${rgb}) 66%, #05060f)`);
      } else {
        body.addColorStop(0, "#272d5c");
        body.addColorStop(0.5, "#1b2048");
        body.addColorStop(0.5, "#151939");
        body.addColorStop(1, "#0f122b");
      }
      pen.fillStyle = body;
      pen.beginPath();
      pen.roundRect(0, 0, wide, tall, wide * 0.13);
      pen.fill();
      if (letter) {
        pen.fillStyle = `rgb(${rgb})`;
        pen.font = `800 ${tall * 0.7}px ${font}`;
        pen.textAlign = "center";
        pen.fillText(letter, wide / 2, tall * 0.755);
      }
      pen.fillStyle = "rgb(5 6 15 / 0.7)";
      pen.fillRect(0, Math.floor(tall / 2) - 1, wide, Math.max(1, Math.round(tall * 0.02)));
      // Every meaning needs a few dozen of these, and a search can run through hundreds.
      if (sprites.size > 600) sprites.clear();
      sprites.set(face, made);
      return made;
    };

    /** Every flap is on whole pixels and stays inside its own place, so one can be drawn again without the others. */
    const drawFlap = (flap: Flap, i: number) => {
      const x = (i % COLUMNS) * (wide + gap);
      const y = Math.floor(i / COLUMNS) * (tall + gap);
      context.clearRect(x, y, wide, tall);
      const from = sprite(flap.now);
      if (!flap.at) {
        context.drawImage(from, x, y);
        return;
      }
      const to = sprite(flap.next);
      const half = Math.floor(tall / 2);
      context.drawImage(to, 0, 0, wide, half, x, y, wide, half);
      context.drawImage(from, 0, half, wide, tall - half, x, y + half, wide, tall - half);
      // The top half falls forward, and past the middle you see its back.
      const swing = Math.cos(flap.at * Math.PI);
      const reach = Math.abs(swing) * half;
      if (swing > 0) context.drawImage(from, 0, 0, wide, half, x, y + half - reach, wide, reach);
      else context.drawImage(to, 0, half, wide, tall - half, x, y + half, wide, reach);
      context.fillStyle = `rgb(5 6 15 / ${0.55 * (1 - Math.abs(swing))})`;
      context.fillRect(x, swing > 0 ? y + half - reach : y + half, wide, reach);
    };

    const draw = () => {
      if (wide) flaps.forEach(drawFlap);
    };

    const tick = (now: number) => {
      const seconds = Math.min((now - last) / 1000, 0.05);
      last = now;
      let busy = false;
      flaps.forEach((flap, i) => {
        if (!flap.left) return;
        busy = true;
        flap.wait -= seconds;
        if (flap.wait > 0) return;
        flap.at += seconds / FLIP;
        if (flap.at >= 1) {
          flap.now = flap.next;
          flap.at = 0;
          flap.left--;
          flap.next = flap.left > 1 ? between(flap.target) : flap.target;
        }
        if (wide) drawFlap(flap, i);
      });
      frame = busy ? requestAnimationFrame(tick) : 0;
    };

    show.current = (faces, quick) => {
      faces.forEach((face, i) => {
        const flap = flaps[i];
        flap.target = face;
        if (calm.matches) {
          Object.assign(flap, { now: face, at: 0, left: 0 });
        } else if (flap.left) {
          flap.left = Math.max(flap.left, 2);
        } else if (flap.now !== face) {
          flap.left = quick ? 2 : 3 + Math.floor(Math.random() * 4);
          flap.wait = ((i % COLUMNS) * 0.022 + Math.floor(i / COLUMNS) * 0.05 + Math.random() * 0.08) * (quick ? 0.35 : 1);
          flap.next = between(face);
        }
      });
      if (calm.matches) draw();
      else if (!frame) {
        last = performance.now();
        frame = requestAnimationFrame(tick);
      }
    };

    const resize = new ResizeObserver(() => {
      // Leaving the page takes the board's size away just before the board itself.
      if (!canvas.clientWidth) return;
      const ratio = Math.min(window.devicePixelRatio || 1, 2);
      const width = Math.round(canvas.clientWidth * ratio);
      gap = Math.max(1, Math.round(width * 0.0045));
      wide = Math.floor((width - gap * (COLUMNS - 1)) / COLUMNS);
      tall = Math.round(wide * 1.36);
      canvas.width = COLUMNS * wide + (COLUMNS - 1) * gap;
      canvas.height = ROWS * tall + (ROWS - 1) * gap;
      sprites.clear();
      draw();
    });
    resize.observe(canvas);
    let gone = false;
    // Only the site's own font: the promise fails if any of its stand-ins isn't installed.
    void document.fonts.load(`800 40px ${font.split(",")[0]}`).then(() => {
      if (gone) return;
      sprites.clear();
      draw();
    });
    return () => {
      gone = true;
      resize.disconnect();
      cancelAnimationFrame(frame);
    };
  }, []);

  useEffect(() => {
    show.current(layOut(term, meaning, rgb), quick);
  }, [term, meaning, rgb, quick]);

  return <canvas ref={canvasRef} aria-hidden="true" className={styles.flaps} />;
}
