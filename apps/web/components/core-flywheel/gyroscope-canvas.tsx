"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { asSolid, disposeAll, haloGeometry, ringGeometry, solidMaterials } from "@/components/complete-guide/solid-light";
import { arcTint, buildWheel, RIM } from "@/components/home/wheel-scene";
import { labelMover, openStage, type WheelState } from "@/components/home/wheel-stage";
import { useReducedMotion } from "@/components/motion";
import { cn } from "@/lib/utils";
import type { GyroRing } from "./gyroscope";

/**
 * The home page's flywheel, held by three rings. Each ring hangs in the one
 * outside it on its own axis, as in a real gyroscope, so whatever you do to
 * them the wheel in the middle keeps its plane. Drag to turn them; scrolling
 * spins the wheel up. When it runs at all is up to the stage (wheel-stage.ts).
 */

/** Centre line of each ring, from the outside in, in the wheel's units. */
const RADII = [7.7, 6.55, 5.4] as const;
/** The angles each ring comes back to. With reduced motion it stays there. */
const POSE = [-0.66, 0.7, 0.62] as const;
/** How far it sways to either side of that, and how fast, in radians and radians per second. */
const SWAY = [0.3, 0.38, 0.5] as const;
const TEMPO = [0.31, 0.43, 0.37] as const;
/** What runs in each ring's channel: messages both ways, a string of beads, one pointer. */
const LIGHTS = [
  { pulses: 2, pace: 0.1, tail: 9 },
  { pulses: 14, pace: 0.028, tail: 3 },
  { pulses: 1, pace: 0.2, tail: 4 },
] as const;
const IDLE = 0.9;
const MAX_SPEED = 9;

interface GyroscopeCanvasProps {
  className?: string;
  rings: readonly GyroRing[];
  /** The element whose box the gyroscope fills; the canvas itself is as large as the cover. */
  frame: RefObject<HTMLElement | null>;
  /** The ring being pointed at, if there is one. */
  lit: RefObject<number | null>;
  onState: (state: WheelState) => void;
}

export default function GyroscopeCanvas({ className, rings, frame, lit, onState }: GyroscopeCanvasProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const labelsRef = useRef<HTMLDivElement>(null);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    const root = rootRef.current;
    const labelLayer = labelsRef.current;
    if (!root || !labelLayer) return;

    return openStage(root, { fov: 30, depth: true, gpuOnly: true, reducedMotion, onState }, (stage) => {
      const { scene, camera, renderer, signal } = stage;
      const time = { value: 0 };
      const whole = new THREE.Group();
      scene.add(whole);
      scene.matrixWorldAutoUpdate = false;

      // --- Rings, each inside the one before ----------------------------------
      const axes = [new THREE.Vector3(0, 1, 0), new THREE.Vector3(1, 0, 0), new THREE.Vector3(0, 1, 0)];
      const parts = rings.map((ring, i) => {
        const tint = arcTint(ring.hex);
        const radius = RADII[i];
        const { metal, halo, lit: glow } = solidMaterials({ tint, time, ...LIGHTS[i] });
        const group = new THREE.Group();
        group.add(
          new THREE.Mesh(
            ringGeometry({ inner: radius - 0.33, outer: radius + 0.33, depth: 1, bevel: 0.12, channel: 0.2, faceChannel: 0.12 }),
            metal,
          ),
        );
        const glowing = new THREE.Mesh(haloGeometry(radius, 0.95), halo);
        glowing.renderOrder = 2;
        group.add(glowing);
        // The two bearings it hangs by, on its own axis.
        const outside = i ? RADII[i - 1] - 0.33 : radius + 0.95;
        const length = outside - radius - 0.2;
        for (const side of [-1, 1]) {
          const pin = new THREE.Mesh(asSolid(new THREE.CylinderGeometry(0.13, 0.13, length, 20)), metal);
          const cap = new THREE.Mesh(asSolid(new THREE.CylinderGeometry(0.29, 0.29, 0.16, 24), true), metal);
          for (const [part, at] of [
            [pin, radius + 0.25 + length / 2],
            [cap, radius + 0.36],
          ] as const) {
            part.position.copy(axes[i]).multiplyScalar(side * at);
            if (axes[i].x) part.rotation.z = Math.PI / 2;
            group.add(part);
          }
        }
        // Where its label hangs: between two bearings.
        const angle = [0.72, 2.5, -0.86][i];
        const anchor = new THREE.Vector3(Math.cos(angle) * radius, Math.sin(angle) * radius, 0);
        return { group, glow, anchor };
      });
      const [outer, middle, inner] = parts.map(({ group }) => group);
      whole.add(outer);
      outer.add(middle);
      middle.add(inner);

      // --- The wheel ----------------------------------------------------------
      const { wheel, uniforms, sparkSize, dispose } = buildWheel({ lamps: [], sparks: root.clientWidth < 700 ? 140 : 300 });
      wheel.scale.setScalar(4.1 / RIM);
      wheel.traverse((part) => {
        // It's inside something solid here, so what's in front of it hides it.
        if ("material" in part && !(part instanceof THREE.Sprite)) (part.material as THREE.Material).depthTest = true;
        part.renderOrder = 1;
      });
      // It lies across the innermost ring's axis, and spins on its own.
      const hung = new THREE.Group();
      hung.rotation.x = -Math.PI / 2;
      hung.add(wheel);
      inner.add(hung);

      // --- Layout -------------------------------------------------------------
      const pose = { x: 0, y: 0, distance: 30 };
      const layout = () => {
        const { width, height } = stage;
        const box = root.getBoundingClientRect();
        const fill = frame.current?.getBoundingClientRect() ?? box;
        const reach = (RADII[0] + 1.25) * 2;
        const scale = Math.min(fill.width, fill.height) / reach;
        pose.x = (fill.left + fill.width / 2 - box.left - width / 2) / scale;
        pose.y = (height / 2 - (fill.top + fill.height / 2 - box.top)) / scale;
        pose.distance = height / scale / (2 * Math.tan((camera.fov * Math.PI) / 360));
        // The taller the cover is for its picture, the farther off the camera.
        camera.far = pose.distance + 30;
        camera.updateProjectionMatrix();
        sparkSize.value = 30 * stage.pixelRatio * ((reach * scale) / 700);
      };

      // --- Frame --------------------------------------------------------------
      const moveLabel = (Array.from(labelLayer.children) as HTMLElement[]).map((label) => labelMover(label, " translate(-50%, -50%)"));
      const angles: number[] = [...POSE];
      const speeds: number[] = [0, 0, 0];
      const levels = [0, 0, 0];
      const pointer = { x: 0, y: 0 };
      const lean = { x: 0, y: 0 };
      const point = new THREE.Vector3();
      let speed = 6;
      /** Seconds since it started; the rings swing into place over the first two. */
      let running = stage.canSpin ? 0 : Number.POSITIVE_INFINITY;
      let grip: { id: number; x: number; y: number; at: number } | null = null;

      const draw = () => {
        const opening = 1 - Math.pow(1 - Math.min(running / 2.4, 1), 3);
        whole.position.set(pose.x, pose.y, 0);
        whole.rotation.set(0.36 + lean.y * 0.14, lean.x * 0.2, -0.2);
        whole.scale.setScalar(0.9 + 0.1 * opening);
        parts.forEach(({ group }, i) => {
          group.quaternion.setFromAxisAngle(axes[i], angles[i] + (1 - opening) * [1.6, -2.2, 2.8][i]);
        });
        camera.position.set(0, 0, pose.distance);
        scene.updateMatrixWorld();
        camera.updateMatrixWorld();
        parts.forEach(({ group, glow, anchor }, i) => {
          glow.value = levels[i];
          point.copy(anchor).applyMatrix4(group.matrixWorld);
          const near = THREE.MathUtils.clamp((point.z / RADII[0] + 1) / 2, 0, 1);
          point.project(camera);
          moveLabel[i](
            ((point.x + 1) / 2) * stage.width,
            ((1 - point.y) / 2) * stage.height,
            opening * Math.min(0.62 + near * 0.38 + levels[i], 1),
            0.86 + near * 0.2 + levels[i] * 0.08,
          );
        });
        renderer.render(scene, camera);
      };

      const step = (dt: number) => {
        running += dt;
        time.value += dt;
        uniforms.uTime.value += dt;
        speed = IDLE + (speed - IDLE) * Math.exp(-0.62 * dt);
        uniforms.uSpin.value += speed * dt;
        uniforms.uEnergy.value += (THREE.MathUtils.clamp((speed - IDLE) / 5, 0, 1) - uniforms.uEnergy.value) * Math.min(dt * 5, 1);
        const ease = 1 - Math.exp(-3 * dt);
        lean.x += (pointer.x - lean.x) * ease;
        lean.y += (pointer.y - lean.y) * ease;
        for (let i = 0; i < parts.length; i++) {
          // Once let go it coasts, and ends up where it would have been: the
          // nearest of the turns that look the same.
          const home = POSE[i] + SWAY[i] * Math.sin(time.value * TEMPO[i] + i);
          const away = angles[i] - home - Math.round((angles[i] - home) / Math.PI) * Math.PI;
          const calm = grip ? 0 : 1;
          speeds[i] += (-away * 1.6 * calm - speeds[i] * (grip ? 7 : 1.5)) * Math.min(dt, 0.05);
          angles[i] += speeds[i] * dt;
          levels[i] += ((lit.current === i ? 1 : 0) - levels[i]) * (1 - Math.exp(-9 * dt));
        }
        draw();
      };

      // --- Input --------------------------------------------------------------
      /** Pixels to drag for one radian. */
      const scale = () => Math.min(stage.width, stage.height) / 3.4;
      const release = (event?: PointerEvent) => {
        if (event && event.pointerId !== grip?.id) return;
        grip = null;
        delete root.dataset.grabbing;
      };
      root.addEventListener(
        "pointerdown",
        (event) => {
          if (!stage.running || event.button !== 0 || !event.isPrimary) return;
          grip = { id: event.pointerId, x: event.clientX, y: event.clientY, at: event.timeStamp };
          root.setPointerCapture(event.pointerId);
          root.dataset.grabbing = "";
        },
        { signal },
      );
      root.addEventListener(
        "pointermove",
        (event) => {
          if (event.pointerId !== grip?.id) return;
          const dt = Math.max(event.timeStamp - grip.at, 8) / 1000;
          const across = (event.clientX - grip.x) / scale();
          const down = (event.clientY - grip.y) / scale();
          grip = { ...grip, x: event.clientX, y: event.clientY, at: event.timeStamp };
          // The outer ring takes the sideways part, the middle one the rest, and the inner one is dragged along.
          [across, down, across * 0.6 - down * 0.4].forEach((by, i) => {
            angles[i] += by;
            speeds[i] = THREE.MathUtils.clamp(speeds[i] + (by / dt - speeds[i]) * 0.5, -5, 5);
          });
          speed = Math.min(speed + (Math.abs(across) + Math.abs(down)) * 1.4, MAX_SPEED);
        },
        { signal, passive: true },
      );
      root.addEventListener("pointerup", release, { signal });
      root.addEventListener("pointercancel", release, { signal });
      window.addEventListener(
        "pointermove",
        (event) => {
          if (!stage.running || grip) return;
          pointer.x = (event.clientX / window.innerWidth) * 2 - 1;
          pointer.y = (event.clientY / window.innerHeight) * 2 - 1;
        },
        { signal, passive: true },
      );
      let scrollY = window.scrollY;
      window.addEventListener(
        "scroll",
        () => {
          const delta = Math.abs(window.scrollY - scrollY);
          scrollY = window.scrollY;
          if (stage.running) speed = Math.min(speed + Math.min(delta, 120) * 0.01, MAX_SPEED);
        },
        { signal, passive: true },
      );
      const resized = new ResizeObserver(() => stage.refresh());
      if (frame.current) resized.observe(frame.current);

      return {
        layout,
        draw,
        step,
        settle: () => {
          running = Number.POSITIVE_INFINITY;
        },
        dispose: () => {
          resized.disconnect();
          release();
          disposeAll(outer);
          dispose();
        },
      };
    });
  }, [frame, lit, onState, reducedMotion, rings]);

  return (
    <div ref={rootRef} className={cn("touch-pan-y touch-pinch-zoom", className)}>
      <div ref={labelsRef} aria-hidden="true" className="pointer-events-none absolute inset-0 select-none overflow-hidden">
        {rings.map((ring) => (
          <span
            key={ring.name}
            className="absolute left-0 top-0 whitespace-nowrap rounded-full border bg-[#070a18]/85 px-3 py-1 font-mono text-sm font-bold text-white opacity-0 will-change-transform"
            style={{ borderColor: `${ring.hex}aa`, boxShadow: `0 0 22px ${ring.hex}66` }}
          >
            {ring.name}
          </span>
        ))}
      </div>
    </div>
  );
}
