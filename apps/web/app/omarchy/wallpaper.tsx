"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { buildWheel, LAMP_SIZE, RIM } from "@/components/home/wheel-scene";
import { openStage, pointOnWheel, turnBetween, type WheelState } from "@/components/home/wheel-stage";
import { WHEEL_TOOLS } from "@/components/home/wheel-tools";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn } from "@/lib/utils";

/** Radians per second: a little over one turn a minute. */
const IDLE = 0.12;
const MAX_SPEED = 8;
/** Fraction of the extra speed lost per second. */
const FRICTION = 0.7;

interface WallpaperProps {
  className?: string;
  /** Speed waiting to be given to the wheel. Whoever opens a window adds some. */
  push: RefObject<number>;
  onState: (state: WheelState) => void;
}

/** The flywheel as the desktop's wallpaper. It can be grabbed wherever no window covers it. */
export default function Wallpaper({ className, push, onState }: WallpaperProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    const root = rootRef.current;
    if (!root) return;

    return openStage(root, { fov: 36, reducedMotion, onState }, (stage) => {
      const { scene, camera, renderer, signal } = stage;
      const { wheel, rim, setLamp, uniforms, sparkSize, dispose } = buildWheel({
        lamps: WHEEL_TOOLS.map((tool) => tool.hex),
        sparks: root.clientWidth < 640 ? 160 : 360,
        mark: false,
      });
      WHEEL_TOOLS.forEach((_, i) => setLamp(i, LAMP_SIZE * 0.9));
      scene.add(wheel);

      const layout = () => {
        const { width, height } = stage;
        // Bigger than the screen, so its rim runs out over the edges.
        const size = Math.max(width * 1.18, height * 1.5);
        const unit = (RIM * 2) / size;
        wheel.position.set(0.05 * width * unit, -0.05 * height * unit, 0);
        wheel.rotation.set(-0.92, 0, 0);
        wheel.rotateOnWorldAxis(new THREE.Vector3(0, 0, 1), -0.34);
        camera.position.z = (unit * height) / (2 * Math.tan((camera.fov * Math.PI) / 360));
        sparkSize.value = 34 * stage.pixelRatio * (height / 620);
      };

      const draw = () => {
        rim.rotation.z = uniforms.uSpin.value;
        renderer.render(scene, camera);
      };

      let speed = 1.6;
      let grip: { id: number; angle: number; at: number } | null = null;

      const step = (dt: number) => {
        speed = Math.min(speed + push.current, MAX_SPEED);
        push.current = 0;
        if (grip) {
          // The hand turns it directly; holding it still stops it.
          speed *= Math.exp(-9 * dt);
        } else {
          speed = IDLE + (speed - IDLE) * Math.exp(-FRICTION * dt);
          uniforms.uSpin.value += speed * dt;
        }
        uniforms.uTime.value += dt;
        const energy = THREE.MathUtils.clamp((Math.abs(speed) - IDLE) / 4.5, 0, 1);
        uniforms.uEnergy.value += (energy - uniforms.uEnergy.value) * Math.min(dt * 5, 1);
        draw();
      };

      // The desktop is tilted, so where the pointer is on the page doesn't say where it is on the
      // wallpaper. An event's offset does: the browser takes the tilt out of it.
      const angleAt = (event: PointerEvent) =>
        pointOnWheel({ clientX: event.offsetX, clientY: event.offsetY }, new DOMRect(0, 0, stage.width, stage.height), camera, wheel)?.angle;

      root.addEventListener(
        "pointerdown",
        (event) => {
          if (!stage.running || event.button !== 0 || !event.isPrimary) return;
          const angle = angleAt(event);
          if (angle === undefined) return;
          root.setPointerCapture(event.pointerId);
          grip = { id: event.pointerId, angle, at: event.timeStamp };
          root.dataset.grabbing = "";
        },
        { signal },
      );
      root.addEventListener(
        "pointermove",
        (event) => {
          if (event.pointerId !== grip?.id) return;
          const angle = angleAt(event);
          if (angle === undefined) return;
          const dt = Math.max(event.timeStamp - grip.at, 8) / 1000;
          const limit = MAX_SPEED * 1.6 * dt;
          const turn = THREE.MathUtils.clamp(turnBetween(grip.angle, angle), -limit, limit);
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
      root.addEventListener("pointerup", release, { signal });
      root.addEventListener("pointercancel", release, { signal });

      return {
        layout,
        draw,
        step,
        // It kept coasting while nobody was looking.
        resume: (away) => {
          speed = IDLE + (speed - IDLE) * Math.exp(-FRICTION * away);
        },
        dispose: () => {
          delete root.dataset.grabbing;
          dispose();
        },
      };
    });
  }, [onState, push, reducedMotion]);

  return <div ref={rootRef} className={cn("touch-pan-y touch-pinch-zoom", className)} />;
}
