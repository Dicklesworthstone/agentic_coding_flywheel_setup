"use client";

import { type RefObject, useEffect, useRef, useState } from "react";
import * as THREE from "three";
import { buildWheel, RIM } from "@/components/home/wheel-scene";
import { gripWheel, openStage, pointOnWheel, type WheelState } from "@/components/home/wheel-stage";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn } from "@/lib/utils";

const MAX_SPEED = 6;
/** Fraction of its speed the wheel loses in a second. */
const FRICTION = 0.5;
/** Radians per second for each step you finish, and for each box you tick. */
const STEP_PUSH = 3.4;
const TICK_PUSH = 1.5;

interface ProgressWheelProps {
  className?: string;
  /** A circle on the page that the wheel's rim lies on. */
  outline: RefObject<HTMLElement | null>;
  /** From the hub to the middle one of the steps, in radians. */
  facing: number;
  /** The angle from there to the first step, and to the last. */
  sweep: number;
  step: number;
  steps: number;
  onState: (state: WheelState) => void;
}

/**
 * The flywheel whose rim the wizard's steps sit on. Each thing you finish gives it
 * a push, and it coasts to a stop. Then it doesn't draw any more either: these pages
 * stay open for as long as the installer runs.
 */
export default function ProgressWheel({ className, outline, facing, sweep, step, steps, onState }: ProgressWheelProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const pushRef = useRef<((speed: number) => void) | null>(null);
  const stepRef = useRef(step);
  const reducedMotion = useReducedMotion();
  // The page has one wheel for wide screens and one for small ones, and only one of them shows.
  const [shown, setShown] = useState(false);

  useEffect(() => {
    if (!rootRef.current) return;
    const resized = new ResizeObserver(([entry]) => setShown(entry.contentRect.width > 0));
    resized.observe(rootRef.current);
    return () => resized.disconnect();
  }, []);

  useEffect(() => {
    const forward = Math.sign(step - stepRef.current);
    stepRef.current = step;
    pushRef.current?.(forward * STEP_PUSH);
  }, [step]);

  useEffect(() => {
    const root = rootRef.current;
    if (!root || !shown) return;

    return openStage(root, { fov: 34, gpuOnly: true, reducedMotion, onState }, (stage) => {
      const { scene, camera, renderer, signal } = stage;
      const { wheel, uniforms, sparkSize, dispose } = buildWheel({ lamps: [], sweep, sparks: 900, mark: false });
      scene.add(wheel);
      // Seen from behind, so that turning forwards goes from the first step to the last.
      wheel.rotation.set(Math.PI, 0, 0);
      wheel.rotateOnWorldAxis(new THREE.Vector3(0, 0, 1), facing);

      let speed = stage.canSpin ? 2.2 : 0;
      let sparkle = 0;
      /** The further you are, the brighter it stays. */
      const glow = () => 0.24 + 0.36 * (stepRef.current / steps);
      uniforms.uEnergy.value = glow();

      const layout = () => {
        const box = root.getBoundingClientRect();
        const rim = outline.current?.getBoundingClientRect() ?? box;
        const unit = (RIM * 2) / Math.max(rim.width, 1);
        wheel.position.set(
          (rim.left + rim.width / 2 - box.left - stage.width / 2) * unit,
          (stage.height / 2 - (rim.top + rim.height / 2 - box.top)) * unit,
          0,
        );
        camera.position.z = (unit * stage.height) / (2 * Math.tan((camera.fov * Math.PI) / 360));
        sparkle = 36 * stage.pixelRatio * (camera.position.z / 11) * (stage.height / 800);
      };

      const draw = () => {
        // Sparks only come off a wheel that turns.
        sparkSize.value = sparkle * THREE.MathUtils.smoothstep(Math.abs(speed), 0, 0.9);
        renderer.render(scene, camera);
      };

      const push = (by: number) => {
        speed = THREE.MathUtils.clamp(speed + by, -MAX_SPEED, MAX_SPEED);
        if (stage.canSpin) {
          stage.wake();
          return;
        }
        speed = 0;
        uniforms.uEnergy.value = glow();
        stage.refresh();
      };
      pushRef.current = push;

      const grip = gripWheel(root, {
        signal,
        maxSpeed: MAX_SPEED,
        ready: () => {
          stage.wake();
          return stage.running;
        },
        angleAt: (event) => pointOnWheel(event, root.getBoundingClientRect(), camera, wheel)?.angle,
        turn: (angle, rate) => {
          uniforms.uSpin.value += angle;
          speed = THREE.MathUtils.clamp(speed + (rate - speed) * 0.45, -MAX_SPEED, MAX_SPEED);
        },
      });

      document.addEventListener(
        "click",
        (event) => {
          const box = event.target instanceof Element && event.target.closest('[role="checkbox"]');
          if (box && box.getAttribute("aria-checked") === "false") push(TICK_PUSH);
        },
        { signal, capture: true },
      );

      return {
        layout,
        draw,
        step: (dt) => {
          if (grip.held) {
            // The hand turns it directly; holding it still stops it.
            speed *= Math.exp(-9 * dt);
          } else {
            speed *= Math.exp(-FRICTION * dt);
            uniforms.uSpin.value += speed * dt;
          }
          uniforms.uTime.value += dt;
          const energy = Math.min(glow() + Math.abs(speed) / 5, 1);
          uniforms.uEnergy.value += (energy - uniforms.uEnergy.value) * Math.min(dt * 5, 1);
          draw();
          return grip.held || Math.abs(speed) > 0.012;
        },
        // It kept coasting while nobody was looking.
        resume: (away) => {
          speed *= Math.exp(-FRICTION * away);
        },
        dispose: () => {
          pushRef.current = null;
          dispose();
        },
      };
    });
  }, [facing, onState, outline, reducedMotion, shown, steps, sweep]);

  return <div ref={rootRef} className={cn("touch-pan-y touch-pinch-zoom", className)} />;
}
