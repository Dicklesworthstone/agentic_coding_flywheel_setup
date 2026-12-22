"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { useReducedMotion } from "@/components/motion";
import { cn } from "@/lib/utils";
import { buildWheel, LAMP_SIZE, RIM } from "./wheel-scene";
import { WHEEL_TOOLS } from "./wheel-tools";

/**
 * The landing page's flywheel, and the physics that make it behave like one.
 * It spins up on load, scrolling adds speed, and it coasts back down to a slow
 * idle. Grab it and the point under your cursor stays under your cursor; let go
 * and it keeps the speed you gave it.
 *
 * - The loop stops while the hero is off screen or the tab is hidden.
 * - Resolution drops once if the first two seconds run slow. If it is still a
 *   slideshow after that, the wheel holds still instead of eating the CPU.
 * - Reduced motion and software rendering get one still frame.
 * - Without WebGL, or once its context is lost, the CSS poster shows instead.
 */

const TAU = Math.PI * 2;
/** Idle speed in radians per second: about one and a half turns a minute. */
const IDLE = 0.15;
const LAUNCH_SPEED = 3.4;
const MAX_SPEED = 9;
/** Fraction of the extra speed lost per second. */
const FRICTION = 0.62;
/** Seconds between one lamp lighting and the next, as the wheel starts. */
const LAMP_STAGGER = 0.11;

/** "off" shows the poster; "still" is one frame that can't be spun. */
export type WheelState = "off" | "still" | "spinning";

interface FlywheelCanvasProps {
  className?: string;
  /** Text the wheel sits behind; rim labels fade out while they cross it. */
  avoid: RefObject<HTMLElement | null>;
  /** Shows the wheel's true speed, in turns per minute. */
  readout: RefObject<HTMLElement | null>;
  onState: (state: WheelState) => void;
}

/** A context, and whether it runs on a real GPU. Null without WebGL 2. */
function openContext(canvas: HTMLCanvasElement) {
  const attributes: WebGLContextAttributes = { alpha: true, antialias: true, depth: false };
  const fast = canvas.getContext("webgl2", { ...attributes, failIfMajorPerformanceCaveat: true });
  if (fast) return { context: fast, software: false };
  const slow = canvas.getContext("webgl2", attributes);
  return slow && { context: slow, software: true };
}

/** 0 to 1 with a small overshoot, for a lamp popping on. */
function pop(t: number): number {
  const x = Math.min(Math.max(t, 0), 1) - 1;
  return 1 + 2.7 * x * x * x + 1.7 * x * x;
}

export default function FlywheelCanvas({ className, avoid, readout, onState }: FlywheelCanvasProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const labelsRef = useRef<HTMLDivElement>(null);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    const root = rootRef.current;
    const labelLayer = labelsRef.current;
    if (!root || !labelLayer) return;

    const canvas = document.createElement("canvas");
    const opened = openContext(canvas);
    if (!opened) return;
    const renderer = new THREE.WebGLRenderer({ canvas, context: opened.context });

    const controller = new AbortController();
    const { signal } = controller;
    let canSpin = !reducedMotion && !opened.software;

    let pixelRatio = Math.min(window.devicePixelRatio, 1.75);
    renderer.setPixelRatio(pixelRatio);
    renderer.setClearColor(0x000000, 0);
    canvas.style.cssText = "position:absolute;inset:0;width:100%;height:100%";
    canvas.setAttribute("aria-hidden", "true");
    root.insertBefore(canvas, labelLayer);

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(38, 1, 0.1, 100);
    const { wheel, rim, anchors, lampSprites, uniforms, sparkSize, dispose } = buildWheel({
      lamps: WHEEL_TOOLS.map((tool) => tool.hex),
      sparks: root.clientWidth < 640 ? 260 : 620,
    });
    scene.add(wheel);

    // --- Layout ---------------------------------------------------------------
    const pose = { x: 0, y: 0, tilt: 0, distance: 0 };
    const ROLL = -0.3;
    let blocked = { left: 0, right: 0, top: 0, bottom: 0 };
    let width = 1;
    let height = 1;
    const layout = () => {
      width = Math.max(root.clientWidth, 1);
      height = Math.max(root.clientHeight, 1);
      renderer.setSize(width, height, false);
      camera.aspect = width / height;
      // The wheel sits beside the copy where there is room, and above the
      // headline where there isn't. The breakpoints match home.module.css.
      const wide = width >= 1024;
      const phone = width < 640;
      const short = !wide && !phone && window.innerHeight <= 540;
      const place = wide
        ? { size: Math.min(width * 0.74, height * 1.32), x: 0.7, y: 0.495 }
        : short
          ? { size: 544, x: 0.74, y: 0.52 }
          : phone
            ? { size: Math.max(width * 1.32, 470), x: 0.54, y: Math.min(0.25, 215 / height) }
            : { size: Math.min(width * 1.32, height * 0.8), x: 0.54, y: 0.3 };
      // World units per pixel at the wheel's distance.
      const unit = (RIM * 2) / place.size;
      pose.distance = (unit * height) / (2 * Math.tan((camera.fov * Math.PI) / 360));
      pose.x = (place.x - 0.5) * width * unit;
      pose.y = (0.5 - place.y) * height * unit;
      pose.tilt = wide ? -0.98 : -0.95;
      sparkSize.value = 34 * pixelRatio * (height / 800) * (wide ? 1 : 0.8);
      camera.updateProjectionMatrix();
      const box = root.getBoundingClientRect();
      const text = avoid.current?.getBoundingClientRect();
      blocked = text
        ? { left: text.left - box.left - 20, right: text.right - box.left + 20, top: text.top - box.top - 64, bottom: text.bottom - box.top + 20 }
        : { left: 0, right: 0, top: 0, bottom: 0 };
    };

    // --- Frame ----------------------------------------------------------------
    const labels = Array.from(labelLayer.children) as HTMLElement[];
    const point = new THREE.Vector3();
    const viewAxis = new THREE.Vector3(0, 0, 1);
    const pointer = { x: 0, y: 0 };
    let speed = LAUNCH_SPEED;
    let yaw = 0;
    let pitch = 0;
    let readoutAt = 0;
    /** Seconds the wheel has been turning; the lamps light up over the first two. */
    let running = canSpin ? 0 : Number.POSITIVE_INFINITY;
    const lit = (i: number) => pop((running - 0.25 - i * LAMP_STAGGER) / 0.45);

    const draw = () => {
      wheel.position.set(pose.x, pose.y, 0);
      wheel.rotation.set(pose.tilt + pitch, yaw, 0);
      wheel.rotateOnWorldAxis(viewAxis, ROLL);
      camera.position.set(0, 0, pose.distance);
      rim.rotation.z = uniforms.uSpin.value;
      uniforms.uIgnition.value = Math.min(Math.max((running - 0.6) / 1.5, 0), 1);
      lampSprites.forEach((lamp, i) => lamp.scale.setScalar(Math.max(LAMP_SIZE * lit(i), 0.001)));
      scene.updateMatrixWorld();

      anchors.forEach((anchor, i) => {
        const label = labels[i];
        if (!label) return;
        point.copy(anchor).applyMatrix4(rim.matrixWorld);
        const near = THREE.MathUtils.clamp((point.z / RIM + 1) / 2, 0, 1);
        point.project(camera);
        const x = ((point.x + 1) / 2) * width;
        const y = ((1 - point.y) / 2) * height;
        // Distance inside the text column, eased over 60px at its edge.
        const inside = Math.min(x - blocked.left, blocked.right - x, y - blocked.top, blocked.bottom - y);
        const clear = 1 - THREE.MathUtils.smoothstep(inside, -40, 20);
        const scale = 0.74 + near * 0.42;
        label.style.transform = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0) translate(-50%, 14px) scale(${scale.toFixed(3)})`;
        label.style.opacity = (clear * (0.72 + near * 0.28) * THREE.MathUtils.clamp(lit(i), 0, 1)).toFixed(3);
      });

      renderer.render(scene, camera);
    };

    // --- Grabbing -------------------------------------------------------------
    const ray = new THREE.Raycaster();
    const plane = new THREE.Plane();
    const normal = new THREE.Vector3();
    const hit = new THREE.Vector3();
    const ndc = new THREE.Vector2();
    let grip: { id: number; angle: number; at: number } | null = null;

    /** Where on the wheel the pointer is, as an angle round the hub. */
    const angleUnder = (event: PointerEvent, box: DOMRect): number | null => {
      ndc.set(((event.clientX - box.left) / width) * 2 - 1, 1 - ((event.clientY - box.top) / height) * 2);
      ray.setFromCamera(ndc, camera);
      normal.set(0, 0, 1).transformDirection(wheel.matrixWorld);
      plane.setFromNormalAndCoplanarPoint(normal, wheel.position);
      if (!ray.ray.intersectPlane(plane, hit)) return null;
      wheel.worldToLocal(hit);
      return Math.atan2(hit.y, hit.x);
    };

    const step = (dt: number, now: number) => {
      if (grip) {
        // The hand turns the wheel directly; holding it still stops it.
        speed *= Math.exp(-9 * dt);
      } else {
        speed = IDLE + (speed - IDLE) * Math.exp(-FRICTION * dt);
        uniforms.uSpin.value += speed * dt;
      }
      running += dt;
      uniforms.uTime.value += dt;
      const energy = THREE.MathUtils.clamp((Math.abs(speed) - IDLE) / 4.5, 0, 1);
      uniforms.uEnergy.value += (energy - uniforms.uEnergy.value) * Math.min(dt * 5, 1);
      const ease = 1 - Math.exp(-3.2 * dt);
      yaw += (pointer.x * 0.16 - yaw) * ease;
      pitch += (pointer.y * 0.1 - pitch) * ease;
      draw();
      if (now - readoutAt > 120 && readout.current) {
        readoutAt = now;
        readout.current.textContent = ((Math.abs(speed) / TAU) * 60).toFixed(1);
      }
    };

    // --- Loop -----------------------------------------------------------------
    let raf = 0;
    let last = 0;
    let stoppedAt = 0;
    let onScreen = true;
    let lost = false;
    let frames = 0;
    let slowFrames = 0;

    const report = () => onState(lost ? "off" : canSpin ? "spinning" : "still");

    const sync = () => {
      const run = canSpin && !lost && onScreen && document.visibilityState === "visible";
      if (run && !raf) {
        const now = performance.now();
        // It kept coasting while nobody was looking.
        if (stoppedAt) speed = IDLE + (speed - IDLE) * Math.exp((-FRICTION * (now - stoppedAt)) / 1000);
        last = 0;
        raf = requestAnimationFrame(loop);
      } else if (!run && raf) {
        cancelAnimationFrame(raf);
        raf = 0;
        stoppedAt = performance.now();
      }
    };

    const judgePace = (elapsed: number) => {
      frames += 1;
      if (elapsed > (pixelRatio > 1 ? 1 / 38 : 1 / 20)) slowFrames += 1;
      if (frames < 120) return;
      const slow = slowFrames > 70;
      if (slow && pixelRatio > 1) {
        pixelRatio = 1;
        renderer.setPixelRatio(1);
        layout();
        frames = 0;
        slowFrames = 0;
      } else if (slow) {
        canSpin = false;
        running = Number.POSITIVE_INFINITY;
        sync();
        draw();
        report();
      }
    };

    function loop(now: number) {
      raf = requestAnimationFrame(loop);
      const elapsed = last ? (now - last) / 1000 : 1 / 60;
      last = now;
      step(Math.min(elapsed, 0.05), now);
      if (frames < 120) judgePace(elapsed);
    }

    layout();
    draw();
    report();

    // --- Input ----------------------------------------------------------------
    root.addEventListener(
      "pointerdown",
      (event) => {
        if (!raf || event.button !== 0 || !event.isPrimary) return;
        const angle = angleUnder(event, root.getBoundingClientRect());
        if (angle === null) return;
        grip = { id: event.pointerId, angle, at: event.timeStamp };
        root.dataset.grabbing = "";
      },
      { signal },
    );
    window.addEventListener(
      "pointermove",
      (event) => {
        if (!raf) return;
        const box = root.getBoundingClientRect();
        if (!grip) {
          pointer.x = THREE.MathUtils.clamp(((event.clientX - box.left) / width) * 2 - 1, -1, 1);
          pointer.y = THREE.MathUtils.clamp(((event.clientY - box.top) / height) * 2 - 1, -1, 1);
          return;
        }
        if (event.pointerId !== grip.id) return;
        const angle = angleUnder(event, box);
        if (angle === null) return;
        // The short way round, held to the top speed near the hub, where a
        // small move crosses a wide angle.
        const dt = Math.max(event.timeStamp - grip.at, 8) / 1000;
        const limit = MAX_SPEED * 1.6 * dt;
        const turn = THREE.MathUtils.clamp(Math.atan2(Math.sin(angle - grip.angle), Math.cos(angle - grip.angle)), -limit, limit);
        uniforms.uSpin.value += turn;
        speed = THREE.MathUtils.clamp(speed + (turn / dt - speed) * 0.45, -MAX_SPEED, MAX_SPEED);
        grip = { id: grip.id, angle, at: event.timeStamp };
      },
      { signal, passive: true },
    );
    const release = (event: PointerEvent) => {
      if (event.pointerId !== grip?.id) return;
      grip = null;
      delete root.dataset.grabbing;
    };
    window.addEventListener("pointerup", release, { signal });
    window.addEventListener("pointercancel", release, { signal });

    let scrollY = window.scrollY;
    window.addEventListener(
      "scroll",
      () => {
        const delta = Math.abs(window.scrollY - scrollY);
        scrollY = window.scrollY;
        if (raf && !grip) speed = Math.min(speed + Math.min(delta, 120) * 0.006, MAX_SPEED);
      },
      { signal, passive: true },
    );

    document.addEventListener("visibilitychange", sync, { signal });
    const seen = new IntersectionObserver((entries) => {
      onScreen = entries[entries.length - 1].isIntersecting;
      sync();
    });
    seen.observe(root);
    // Resizing clears the canvas, so it is redrawn before the browser paints.
    const resized = new ResizeObserver(() => {
      if (lost) return;
      layout();
      draw();
    });
    resized.observe(root);
    if (avoid.current) resized.observe(avoid.current);

    canvas.addEventListener(
      "webglcontextlost",
      () => {
        lost = true;
        // A dead canvas can paint white, so it goes at once.
        canvas.style.visibility = "hidden";
        sync();
        report();
      },
      { signal },
    );
    canvas.addEventListener(
      "webglcontextrestored",
      () => {
        lost = false;
        canvas.style.visibility = "";
        layout();
        draw();
        sync();
        report();
      },
      { signal },
    );

    return () => {
      controller.abort();
      cancelAnimationFrame(raf);
      seen.disconnect();
      resized.disconnect();
      delete root.dataset.grabbing;
      dispose();
      renderer.dispose();
      // Browsers allow about 16 live contexts, and each visit opens one.
      opened.context.getExtension("WEBGL_lose_context")?.loseContext();
      canvas.remove();
    };
  }, [avoid, onState, readout, reducedMotion]);

  return (
    <div ref={rootRef} className={cn("touch-pan-y touch-pinch-zoom", className)}>
      <div ref={labelsRef} aria-hidden="true" className="pointer-events-none absolute inset-0 select-none overflow-hidden">
        {WHEEL_TOOLS.map((tool) => (
          <span
            key={tool.name}
            className="absolute left-0 top-0 whitespace-nowrap rounded-full border bg-[#070a18]/80 px-2.5 py-1 font-mono text-xs font-bold text-white opacity-0 will-change-transform sm:text-sm"
            style={{ borderColor: `${tool.hex}99`, boxShadow: `0 0 18px ${tool.hex}55` }}
          >
            {tool.name}
          </span>
        ))}
      </div>
    </div>
  );
}
