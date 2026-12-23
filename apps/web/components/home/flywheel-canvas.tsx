"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { useReducedMotion } from "@/components/motion";
import { cn } from "@/lib/utils";
import { buildWheel, LAMP_SIZE, RIM } from "./wheel-scene";
import { labelMover, openStage, pointOnWheel, turnBetween, type WheelState } from "./wheel-stage";
import { WHEEL_TOOLS } from "./wheel-tools";

/**
 * The landing page's flywheel, and the physics that make it behave like one.
 * It spins up on load, scrolling adds speed, and it coasts back down to a slow
 * idle. Grab it and the point under your cursor stays under your cursor; let go
 * and it keeps the speed you gave it. When it runs at all is up to the stage
 * (wheel-stage.ts).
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

interface FlywheelCanvasProps {
  className?: string;
  /** Text the wheel sits behind; rim labels fade out while they cross it. */
  avoid: RefObject<HTMLElement | null>;
  /** Shows the wheel's true speed, in turns per minute. */
  readout: RefObject<HTMLElement | null>;
  onState: (state: WheelState) => void;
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

    return openStage(root, { fov: 38, reducedMotion, onState }, (stage) => {
      const { scene, camera, renderer, signal } = stage;
      const { wheel, rim, anchors, setLamp, uniforms, sparkSize, dispose } = buildWheel({
        lamps: WHEEL_TOOLS.map((tool) => tool.hex),
        sparks: root.clientWidth < 640 ? 260 : 620,
      });
      scene.add(wheel);
      // `draw` does it, because the labels need the wheel's place before it's drawn.
      scene.matrixWorldAutoUpdate = false;

      // --- Layout -------------------------------------------------------------
      const pose = { x: 0, y: 0, tilt: 0, distance: 0 };
      const ROLL = -0.3;
      let blocked = { left: 0, right: 0, top: 0, bottom: 0 };
      const layout = () => {
        const { width, height } = stage;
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
        sparkSize.value = 34 * stage.pixelRatio * (height / 800) * (wide ? 1 : 0.8);
        const box = root.getBoundingClientRect();
        const text = avoid.current?.getBoundingClientRect();
        blocked = text
          ? { left: text.left - box.left - 20, right: text.right - box.left + 20, top: text.top - box.top - 64, bottom: text.bottom - box.top + 20 }
          : { left: 0, right: 0, top: 0, bottom: 0 };
      };

      // --- Frame --------------------------------------------------------------
      const moveLabel = (Array.from(labelLayer.children) as HTMLElement[]).map((label) => labelMover(label, " translate(-50%, 14px)"));
      const point = new THREE.Vector3();
      const viewAxis = new THREE.Vector3(0, 0, 1);
      const pointer = { x: 0, y: 0 };
      let speed = LAUNCH_SPEED;
      let yaw = 0;
      let pitch = 0;
      let readoutAt = 0;
      /** Seconds the wheel has been turning; the lamps light up over the first two. */
      let running = stage.canSpin ? 0 : Number.POSITIVE_INFINITY;
      const lit = (i: number) => pop((running - 0.25 - i * LAMP_STAGGER) / 0.45);

      const draw = () => {
        wheel.position.set(pose.x, pose.y, 0);
        wheel.rotation.set(pose.tilt + pitch, yaw, 0);
        wheel.rotateOnWorldAxis(viewAxis, ROLL);
        camera.position.set(0, 0, pose.distance);
        rim.rotation.z = uniforms.uSpin.value;
        uniforms.uIgnition.value = Math.min(Math.max((running - 0.6) / 1.5, 0), 1);
        scene.updateMatrixWorld();
        camera.updateMatrixWorld();

        anchors.forEach((anchor, i) => {
          const on = lit(i);
          setLamp(i, Math.max(LAMP_SIZE * on, 0.001));
          point.copy(anchor).applyMatrix4(rim.matrixWorld);
          const near = THREE.MathUtils.clamp((point.z / RIM + 1) / 2, 0, 1);
          point.project(camera);
          const x = ((point.x + 1) / 2) * stage.width;
          const y = ((1 - point.y) / 2) * stage.height;
          // Distance inside the text column, eased over 60px at its edge.
          const inside = Math.min(x - blocked.left, blocked.right - x, y - blocked.top, blocked.bottom - y);
          const clear = 1 - THREE.MathUtils.smoothstep(inside, -40, 20);
          moveLabel[i](x, y, clear * (0.72 + near * 0.28) * THREE.MathUtils.clamp(on, 0, 1), 0.74 + near * 0.42);
        });

        renderer.render(scene, camera);
      };

      let grip: { id: number; angle: number; at: number } | null = null;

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
          const turns = ((Math.abs(speed) / TAU) * 60).toFixed(1);
          // Setting the text lays it out and paints it again, even when it's the same.
          if (turns !== readout.current.textContent) readout.current.textContent = turns;
        }
      };

      // --- Input --------------------------------------------------------------
      root.addEventListener(
        "pointerdown",
        (event) => {
          if (!stage.running || event.button !== 0 || !event.isPrimary) return;
          const point = pointOnWheel(event, root.getBoundingClientRect(), camera, wheel);
          if (!point) return;
          grip = { id: event.pointerId, angle: point.angle, at: event.timeStamp };
          root.dataset.grabbing = "";
        },
        { signal },
      );
      window.addEventListener(
        "pointermove",
        (event) => {
          if (!stage.running) return;
          const box = root.getBoundingClientRect();
          if (!grip) {
            pointer.x = THREE.MathUtils.clamp(((event.clientX - box.left) / stage.width) * 2 - 1, -1, 1);
            pointer.y = THREE.MathUtils.clamp(((event.clientY - box.top) / stage.height) * 2 - 1, -1, 1);
            return;
          }
          if (event.pointerId !== grip.id) return;
          const point = pointOnWheel(event, box, camera, wheel);
          if (!point) return;
          // Held to the top speed near the hub, where a small move crosses a
          // wide angle.
          const dt = Math.max(event.timeStamp - grip.at, 8) / 1000;
          const limit = MAX_SPEED * 1.6 * dt;
          const turn = THREE.MathUtils.clamp(turnBetween(grip.angle, point.angle), -limit, limit);
          uniforms.uSpin.value += turn;
          speed = THREE.MathUtils.clamp(speed + (turn / dt - speed) * 0.45, -MAX_SPEED, MAX_SPEED);
          grip = { id: grip.id, angle: point.angle, at: event.timeStamp };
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
          if (stage.running && !grip) speed = Math.min(speed + Math.min(delta, 120) * 0.006, MAX_SPEED);
        },
        { signal, passive: true },
      );

      // The text column can change size without the hero doing so.
      const resized = new ResizeObserver(() => stage.refresh());
      if (avoid.current) resized.observe(avoid.current);

      return {
        layout,
        draw,
        step,
        // It kept coasting while nobody was looking.
        resume: (away) => {
          speed = IDLE + (speed - IDLE) * Math.exp(-FRICTION * away);
        },
        settle: () => {
          running = Number.POSITIVE_INFINITY;
        },
        dispose: () => {
          resized.disconnect();
          delete root.dataset.grabbing;
          dispose();
        },
      };
    });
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
