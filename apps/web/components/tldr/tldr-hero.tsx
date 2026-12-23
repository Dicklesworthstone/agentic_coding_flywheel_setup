"use client";

import { type CSSProperties, useEffect, useRef } from "react";
import { showEntry } from "@/components/ui/catalog";
import styles from "./tldr.module.css";

const vars = (values: Record<`--${string}`, string | number>) => values as CSSProperties;

export interface DrumTool {
  id: string;
  short: string;
  name: string;
  hex: string;
}

/** Where it starts: the blues at the top, running down into the pinks. */
const START = 75;
/** Degrees a second when left alone. */
const IDLE = 5;
/** Degrees for each pixel the page scrolls, so the wheel seems to roll along it. */
const ROLL = 0.11;

/**
 * The flywheel seen from its edge, with every tool's name on the rim. It turns
 * by itself, rolls with the page and can be dragged. The catalog below it has
 * the same names in reading order, so this copy is hidden from screen readers.
 *
 * A script turns it, not an animation: Chrome draws the text at 1x while an
 * animation is turning it, which is blurry on a sharper screen.
 */
export function TldrDrum({ tools }: { tools: DrumTool[] }) {
  const drumRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const drum = drumRef.current;
    if (!drum) return;
    const calm = window.matchMedia("(prefers-reduced-motion: reduce)");
    let turn = START;
    let speed = 0;
    let last = 0;
    let frame = 0;
    let scrolled = window.scrollY;
    let grip: { y: number; at: number; moved: number } | null = null;
    let hovering = false;
    const turning = drum.querySelectorAll<HTMLElement>(`.${styles.faces}, .${styles.cap}`);
    const shades = drum.querySelectorAll<HTMLElement>(`.${styles.tread} i`);

    // Set on the elements that need it, because a property the whole wheel
    // inherits would restyle everything in it on every frame.
    const draw = () => {
      for (const part of turning) part.style.rotate = `x ${turn.toFixed(3)}deg`;
      shades.forEach((shade, i) => {
        const angle = (turn / 360 - i / shades.length) * 2 * Math.PI;
        shade.style.opacity = (1 - Math.max(0, Math.cos(angle)) ** 0.8).toFixed(3);
      });
    };
    const tick = (now: number) => {
      const seconds = Math.min((now - last) / 1000, 0.05);
      last = now;
      if (!grip) {
        const target = hovering ? 0 : IDLE;
        speed += (target - speed) * (1 - Math.exp(-seconds * 2.2));
        turn += speed * seconds;
        draw();
      }
      frame = requestAnimationFrame(tick);
    };
    const start = () => {
      if (frame || calm.matches) return;
      last = performance.now();
      frame = requestAnimationFrame(tick);
    };
    const stop = () => {
      cancelAnimationFrame(frame);
      frame = 0;
    };

    const observer = new IntersectionObserver(([entry]) => {
      scrolled = window.scrollY;
      if (entry.isIntersecting) start();
      else stop();
    });
    observer.observe(drum);

    const onScroll = () => {
      const by = window.scrollY - scrolled;
      scrolled = window.scrollY;
      if (!frame) return;
      turn += by * ROLL;
      draw();
    };
    const onCalm = () => (calm.matches ? stop() : start());

    // A finger scrolls the page, which already turns the wheel; a mouse drags it.
    const onDown = (event: PointerEvent) => {
      if (event.pointerType !== "mouse" || event.button !== 0) return;
      grip = { y: event.clientY, at: event.timeStamp, moved: 0 };
      speed = 0;
    };
    const onMove = (event: PointerEvent) => {
      if (!grip) return;
      const by = grip.y - event.clientY;
      const degrees = (by / (drum.offsetHeight / 2)) * 57.3;
      const seconds = Math.max((event.timeStamp - grip.at) / 1000, 0.001);
      speed = speed * 0.6 + (degrees / seconds) * 0.4;
      turn += degrees;
      grip = { y: event.clientY, at: event.timeStamp, moved: grip.moved + Math.abs(by) };
      drum.dataset.grabbing = "";
      draw();
    };
    const onUp = (event: PointerEvent) => {
      if (!grip) return;
      if (event.timeStamp - grip.at > 80) speed = 0;
      speed = Math.max(-420, Math.min(420, speed));
      // A drag that ends on a name shouldn't open it.
      if (grip.moved > 6) window.addEventListener("click", swallow, { capture: true, once: true });
      setTimeout(() => window.removeEventListener("click", swallow, { capture: true }), 0);
      grip = null;
      delete drum.dataset.grabbing;
    };
    const swallow = (event: MouseEvent) => {
      event.preventDefault();
      event.stopPropagation();
    };
    const onEnter = (event: PointerEvent) => {
      hovering = event.pointerType === "mouse";
    };
    const onLeave = () => {
      hovering = false;
    };

    window.addEventListener("scroll", onScroll, { passive: true });
    window.addEventListener("pointermove", onMove);
    window.addEventListener("pointerup", onUp);
    window.addEventListener("pointercancel", onUp);
    drum.addEventListener("pointerdown", onDown);
    drum.addEventListener("pointerenter", onEnter);
    drum.addEventListener("pointerleave", onLeave);
    calm.addEventListener("change", onCalm);
    return () => {
      stop();
      observer.disconnect();
      window.removeEventListener("scroll", onScroll);
      window.removeEventListener("pointermove", onMove);
      window.removeEventListener("pointerup", onUp);
      window.removeEventListener("pointercancel", onUp);
      drum.removeEventListener("pointerdown", onDown);
      drum.removeEventListener("pointerenter", onEnter);
      drum.removeEventListener("pointerleave", onLeave);
      calm.removeEventListener("change", onCalm);
    };
  }, []);

  return (
    <div ref={drumRef} aria-hidden="true" className={styles.drum} style={vars({ "--n": tools.length, "--turn": `${START}deg` })}>
      <div className={styles.barrel}>
        <div className={styles.cap}>
          <i />
        </div>
        <div className={styles.faces}>
          {tools.map((tool, i) => (
            <a
              key={tool.id}
              href={`#${tool.id}`}
              tabIndex={-1}
              draggable={false}
              className={styles.tread}
              style={vars({ "--i": i, "--c": tool.hex })}
              onClick={(event) => {
                event.preventDefault();
                showEntry(tool.id);
              }}
            >
              <b>{tool.short}</b>
              <span>{tool.name}</span>
              <i />
            </a>
          ))}
        </div>
      </div>
    </div>
  );
}
