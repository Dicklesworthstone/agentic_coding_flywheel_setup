"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { mergeGeometries } from "three/addons/utils/BufferGeometryUtils.js";
import { labelMover, openStage, type WheelState } from "@/components/home/wheel-stage";
import { useReducedMotion } from "@/components/motion";
import type { GuidePart } from "@/lib/guide-outlines";
import { cn, spectrumRgb } from "@/lib/utils";
import { asSolid, disposeAll, haloGeometry, ringGeometry, solidMaterials } from "./solid-light";

/**
 * The guide as an engine taken apart: every part is a disc on the same shaft, as
 * thick as the part is long. It comes apart as the page opens. Dragging turns
 * it, scrolling spins it up, and a click on a disc opens its part.
 */

const TAU = Math.PI * 2;
/** How far each disc reaches, from the first to the last. Repeats if a guide gets more parts. */
const REACH = [2.5, 3.15, 3.7, 3.05, 2.6, 3.4, 2.9, 3.75, 3.2, 2.7, 3.9] as const;
const HUB = 0.82;
const SHAFT = 0.34;
/** The gap between two discs, together and apart. */
const TIGHT = 0.06;
const APART = 0.92;
const IDLE = 0.32;
const MAX_SPEED = 6;

interface EngineCanvasProps {
  className?: string;
  parts: readonly GuidePart[];
  /** The element whose box the engine fills; the canvas itself is as large as the cover. */
  frame: RefObject<HTMLElement | null>;
  onPick: (id: string) => void;
  onState: (state: WheelState) => void;
}

/** How far each part's disc reaches, how thick it is, and how wide its rim. */
function discShapes(parts: readonly GuidePart[]) {
  const longest = Math.max(...parts.map((part) => part.words));
  return parts.map((part, i) => ({
    reach: REACH[i % REACH.length],
    depth: 0.3 + (part.words / longest) * 0.95,
    band: i % 2 ? 0.62 : 0.86,
  }));
}

/** The metal of one disc: its rim, hub and spokes, and teeth on every other one. */
function discSolid({ reach, depth, band }: ReturnType<typeof discShapes>[number], i: number): THREE.BufferGeometry {
  const pieces = [
    ringGeometry({ inner: reach - band, outer: reach, depth, bevel: 0.07, channel: Math.min(depth * 0.34, 0.2), faceChannel: 0.15, segments: 128 }),
    ringGeometry({ inner: SHAFT, outer: HUB, depth: depth * 0.8, bevel: 0.06, faceChannel: 0.07, segments: 64 }),
  ];
  const spokes = 3 + ((i * 2) % 5);
  for (let k = 0; k < spokes; k++) {
    const spoke = new THREE.BoxGeometry(reach - band - HUB + 0.12, 0.34, depth * 0.42);
    spoke.translate((reach - band + HUB) / 2, 0, 0);
    pieces.push(asSolid(spoke.rotateZ((k / spokes) * TAU)));
  }
  if (i % 2 === 0) {
    const teeth = Math.round(reach * 9);
    for (let k = 0; k < teeth; k++) {
      const tooth = new THREE.BoxGeometry(0.3, 0.3, depth * 0.62);
      tooth.translate(reach + 0.09, 0, 0);
      pieces.push(asSolid(tooth.rotateZ((k / teeth) * TAU)));
    }
  }
  for (const piece of pieces) piece.deleteAttribute("uv");
  const solid = mergeGeometries(pieces);
  for (const piece of pieces) piece.dispose();
  return solid;
}

export default function EngineCanvas({ className, parts, frame, onPick, onState }: EngineCanvasProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const labelsRef = useRef<HTMLDivElement>(null);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    const root = rootRef.current;
    const labelLayer = labelsRef.current;
    if (!root || !labelLayer) return;

    const shapes = discShapes(parts);
    const solids: THREE.BufferGeometry[] = [];
    let close: (() => void) | undefined;
    // One disc after the other, so a scroll or a tap in between needn't wait for all of them.
    const turnNext = () => {
      if (solids.length === shapes.length) {
        close = open();
        return;
      }
      solids.push(discSolid(shapes[solids.length], solids.length));
      timer = window.setTimeout(turnNext);
    };
    let timer = window.setTimeout(turnNext);

    const open = () => openStage(root, { fov: 26, depth: true, gpuOnly: true, reducedMotion, onState }, (stage) => {
      const { scene, camera, renderer, signal } = stage;
      const time = { value: 0 };
      const engine = new THREE.Group();
      scene.add(engine);
      scene.matrixWorldAutoUpdate = false;

      // --- One disc for each part ---------------------------------------------
      const discs = shapes.map(({ reach, depth, band }, i) => {
        const [r, g, b] = spectrumRgb(i / (parts.length - 1)).split(", ").map((value) => Number(value) / 255);
        const { metal, halo, lit } = solidMaterials({
          tint: new THREE.Color(r, g, b),
          time,
          pulses: 1 + (i % 3),
          pace: 0.16,
          tail: 5,
        });

        const group = new THREE.Group();
        const turning = new THREE.Group();
        turning.add(new THREE.Mesh(solids[i], metal));
        turning.rotation.z = i * 1.7;
        const glow = new THREE.Mesh(haloGeometry(reach - band / 2, 0.62, 96), halo);
        glow.renderOrder = 2;
        group.add(turning, glow);
        // What the pointer hits: the whole disc, with the holes between its spokes.
        const target = new THREE.Mesh(new THREE.CylinderGeometry(reach + 0.2, reach + 0.2, depth + 0.3, 24));
        target.rotation.x = Math.PI / 2;
        target.visible = false;
        target.userData.index = i;
        group.add(target);
        engine.add(group);
        return { group, turning, target, lit, depth, reach };
      });

      const solidDepth = discs.reduce((sum, disc) => sum + disc.depth, 0);
      const span = solidDepth + APART * (discs.length - 1);
      const { metal: steel, halo: shaftGlow } = solidMaterials({ tint: new THREE.Color(0.62, 0.7, 1), time, pulses: 0 });
      const shaft = new THREE.Mesh(asSolid(new THREE.CylinderGeometry(SHAFT * 0.72, SHAFT * 0.72, span + 3.4, 32).rotateX(Math.PI / 2)), steel);
      shaftGlow.dispose();
      engine.add(shaft);

      // --- Layout -------------------------------------------------------------
      const pose = { x: 0, y: 0, distance: 30, slant: 0 };
      const layout = () => {
        const { width, height } = stage;
        const box = root.getBoundingClientRect();
        const fill = frame.current?.getBoundingClientRect() ?? box;
        // Corner to corner of its box.
        const scale = Math.min(fill.width, fill.height) / 16.2;
        pose.x = (fill.left + fill.width / 2 - box.left - width / 2) / scale;
        pose.y = (height / 2 - (fill.top + fill.height / 2 - box.top)) / scale;
        pose.distance = height / scale / (2 * Math.tan((camera.fov * Math.PI) / 360));
        // On a phone the cover is tall and the engine small, so the camera is far off.
        camera.far = pose.distance + 30;
        camera.updateProjectionMatrix();
      };

      // --- Frame --------------------------------------------------------------
      const labels = Array.from(labelLayer.children) as HTMLElement[];
      const moveLabel = labels.map((label) => labelMover(label, " translate(-50%, -50%)"));
      const levels = parts.map(() => 0);
      const lean = { x: 0, y: 0 };
      const pointer = { x: 0, y: 0 };
      const turn = { yaw: 0, pitch: 0 };
      const point = new THREE.Vector3();
      let speed = 3.4;
      let angle = 0;
      let chosen = -1;
      /** Seconds since it started; the discs come apart over the first three. */
      let running = stage.canSpin ? 0 : Number.POSITIVE_INFINITY;

      const draw = () => {
        const opening = 1 - Math.pow(1 - THREE.MathUtils.clamp((running - 0.35) / 2.3, 0, 1), 4);
        const gap = THREE.MathUtils.lerp(TIGHT, APART, opening);
        engine.position.set(pose.x, pose.y, 0);
        engine.rotation.set(0, 0, 0);
        engine.rotateZ(0.5);
        engine.rotateY(-1.1 + turn.yaw + lean.x * 0.13);
        engine.rotateX(turn.pitch + lean.y * 0.1);
        const length = solidDepth + gap * (discs.length - 1);
        shaft.scale.set(1, 1, (length + 3) / (span + 3.4));
        // The first part comes first, nearest to you.
        let at = length / 2;
        for (let i = 0; i < discs.length; i++) {
          const { group, turning, depth, lit } = discs[i];
          group.position.z = at - depth / 2;
          at -= depth + gap;
          group.scale.setScalar(1 + levels[i] * 0.07);
          turning.rotation.z = i * 1.7 + angle;
          lit.value = levels[i];
        }
        camera.position.set(0, 0, pose.distance);
        scene.updateMatrixWorld();
        camera.updateMatrixWorld();
        for (let i = 0; i < discs.length; i++) {
          point.set(0, discs[i].reach + 0.75, 0).applyMatrix4(discs[i].group.matrixWorld).project(camera);
          moveLabel[i](((point.x + 1) / 2) * stage.width, ((1 - point.y) / 2) * stage.height, levels[i], 0.9 + levels[i] * 0.1);
        }
        renderer.render(scene, camera);
      };

      let grip: { id: number; x: number; y: number; at: number; moved: number } | null = null;
      const step = (dt: number) => {
        running += dt;
        time.value += dt;
        speed = IDLE + (speed - IDLE) * Math.exp(-0.7 * dt);
        angle += speed * dt;
        const ease = 1 - Math.exp(-3 * dt);
        lean.x += (pointer.x - lean.x) * ease;
        lean.y += (pointer.y - lean.y) * ease;
        if (!grip) {
          turn.yaw *= Math.exp(-0.5 * dt);
          turn.pitch *= Math.exp(-0.5 * dt);
        }
        for (let i = 0; i < levels.length; i++) levels[i] += ((chosen === i ? 1 : 0) - levels[i]) * (1 - Math.exp(-11 * dt));
        draw();
      };

      // --- Input --------------------------------------------------------------
      const ray = new THREE.Raycaster();
      const targets = discs.map((disc) => disc.target);
      const discAt = (event: PointerEvent) => {
        const box = root.getBoundingClientRect();
        ray.setFromCamera(
          new THREE.Vector2(((event.clientX - box.left) / box.width) * 2 - 1, 1 - ((event.clientY - box.top) / box.height) * 2),
          camera,
        );
        return (ray.intersectObjects(targets, false)[0]?.object.userData.index as number | undefined) ?? -1;
      };
      const release = () => {
        grip = null;
        delete root.dataset.grabbing;
      };
      root.addEventListener(
        "pointerdown",
        (event) => {
          if (!stage.running || event.button !== 0 || !event.isPrimary) return;
          grip = { id: event.pointerId, x: event.clientX, y: event.clientY, at: event.timeStamp, moved: 0 };
          root.setPointerCapture(event.pointerId);
          root.dataset.grabbing = "";
        },
        { signal },
      );
      root.addEventListener(
        "pointermove",
        (event) => {
          if (!stage.running) return;
          if (!grip) {
            if (event.pointerType !== "mouse") return;
            chosen = discAt(event);
            root.dataset.over = chosen < 0 ? "" : "disc";
            return;
          }
          if (event.pointerId !== grip.id) return;
          const across = event.clientX - grip.x;
          const down = event.clientY - grip.y;
          grip = { ...grip, x: event.clientX, y: event.clientY, moved: grip.moved + Math.abs(across) + Math.abs(down) };
          turn.yaw = THREE.MathUtils.clamp(turn.yaw + across / 260, -1.2, 1.5);
          turn.pitch = THREE.MathUtils.clamp(turn.pitch + down / 260, -0.9, 0.9);
          speed = Math.min(speed + (Math.abs(across) + Math.abs(down)) / 130, MAX_SPEED);
        },
        { signal, passive: true },
      );
      root.addEventListener(
        "pointerup",
        (event) => {
          if (event.pointerId !== grip?.id) return;
          const isClick = grip.moved < 8;
          release();
          if (!isClick) return;
          const at = discAt(event);
          // A finger can't hover: the first tap says which part it is, the second opens it.
          if (at >= 0 && at === chosen) onPick(parts[at].id);
          chosen = at;
        },
        { signal },
      );
      root.addEventListener("pointercancel", release, { signal });
      root.addEventListener(
        "pointerleave",
        (event) => {
          // A finger leaves with every tap, and what it chose has to wait for the second.
          if (!grip && event.pointerType === "mouse") chosen = -1;
        },
        { signal },
      );
      window.addEventListener(
        "pointermove",
        (event) => {
          if (!stage.running || grip || event.pointerType !== "mouse") return;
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
          if (stage.running) speed = Math.min(speed + Math.min(delta, 120) * 0.008, MAX_SPEED);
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
          disposeAll(engine);
        },
      };
    });

    return () => {
      window.clearTimeout(timer);
      close?.();
    };
  }, [frame, onPick, onState, parts, reducedMotion]);

  return (
    <div ref={rootRef} className={cn("touch-pan-y touch-pinch-zoom", className)}>
      <div ref={labelsRef} aria-hidden="true" className="pointer-events-none absolute inset-0 select-none overflow-hidden">
        {parts.map((part, i) => {
          const rgb = spectrumRgb(i / (parts.length - 1));
          return (
            <span
              key={part.id}
              className="absolute left-0 top-0 whitespace-nowrap rounded-full border bg-[#070a18]/90 px-3.5 py-1.5 text-[0.9375rem] font-semibold text-white opacity-0 will-change-transform"
              style={{ borderColor: `rgba(${rgb}, 0.75)`, boxShadow: `0 0 26px rgba(${rgb}, 0.5)` }}
            >
              {part.number && (
                <b className="mr-2 font-mono font-extrabold" style={{ color: `rgb(${rgb})` }}>
                  {part.number}
                </b>
              )}
              {part.label}
            </span>
          );
        })}
      </div>
    </div>
  );
}
