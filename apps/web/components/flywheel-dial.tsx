"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { type Arc, arcsGeometry, arcTint, buildArcs, buildWheel, LAMP_SIZE, RIM } from "@/components/home/wheel-scene";
import { labelMover, openStage, pointOnWheel, turnBetween, type WheelState } from "@/components/home/wheel-stage";
import { useReducedMotion } from "@/components/motion";
import { cn } from "@/lib/utils";
import styles from "./flywheel.module.css";

/**
 * The connection map on /flywheel: the landing page's wheel carrying every tool,
 * used as a dial. Whichever tool sits at the mark is the chosen one. Its arcs
 * light up to the tools it works with, and a beam runs from it to the panel.
 * The mark is on the right where the panel sits beside the wheel, and at the
 * bottom where the panel is underneath.
 *
 * It is decoration for assistive technology: the panel has the same choice and
 * the same connections as ordinary controls.
 */

export interface DialTool {
  id: string;
  short: string;
  hex: string;
  /** Core tools ride the inner track. */
  core: boolean;
  /** Ids of the tools it plugs into, then of those that plug into it. */
  links: readonly string[];
  incoming: readonly string[];
}

interface FlywheelDialProps {
  className?: string;
  tools: readonly DialTool[];
  activeId: string;
  /** Where the beam lands. */
  panel: RefObject<HTMLElement | null>;
  onSelect: (id: string) => void;
  onState: (state: WheelState) => void;
}

const TAU = Math.PI * 2;
/** Where the core tools' track runs, as a fraction of the rim. */
const INNER = 0.72;
const MAX_SPEED = 9;
/** Fraction of a flicked wheel's speed lost per second. */
const FRICTION = 1.05;
/** Below this speed, in radians per second, a coasting wheel picks a tool to stop on. */
const CATCH_SPEED = 1.1;
/** Arcs are only drawn while the wheel turns slower than this. */
const ARC_SPEED = 1.7;

const ease = (rate: number, dt: number) => 1 - Math.exp(-rate * dt);
const clamp = THREE.MathUtils.clamp;

export default function FlywheelDial({ className, tools, activeId, panel, onSelect, onState }: FlywheelDialProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const labelsRef = useRef<HTMLDivElement>(null);
  const beamRef = useRef<HTMLDivElement>(null);
  const activeRef = useRef(activeId);
  const showRef = useRef<((id: string) => void) | null>(null);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    activeRef.current = activeId;
    showRef.current?.(activeId);
  }, [activeId]);

  useEffect(() => {
    const root = rootRef.current;
    const labelLayer = labelsRef.current;
    const beam = beamRef.current;
    if (!root || !labelLayer || !beam) return;

    return openStage(root, { fov: 34, reducedMotion, onState }, (stage) => {
      const { scene, camera, renderer, signal } = stage;
      const { wheel, rim, anchors, setLamp, uniforms, sparkSize, dispose } = buildWheel({
        lamps: tools.map((tool) => tool.hex),
        reach: tools.map((tool) => (tool.core ? INNER : 1)),
        sparks: root.clientWidth < 700 ? 160 : 380,
      });
      scene.add(wheel);
      // `draw` does it, because the labels need the wheel's place before it's drawn.
      scene.matrixWorldAutoUpdate = false;
      const slots = tools.length;
      const slotAngle = TAU / slots;
      const indexOf = new Map(tools.map((tool, i) => [tool.id, i]));
      const tints = tools.map((tool) => arcTint(tool.hex));

      // --- Every connection, faintly ------------------------------------------
      const webPoints: number[] = [];
      const webColors: number[] = [];
      tools.forEach((tool, from) => {
        for (const id of tool.links) {
          const to = indexOf.get(id);
          // Two tools that name each other are one line.
          if (to === undefined || (to < from && tools[to].links.includes(tool.id))) continue;
          const mid = anchors[from].clone().add(anchors[to]).multiplyScalar(0.3);
          mid.z = 0.5;
          const line = new THREE.QuadraticBezierCurve3(anchors[from], mid, anchors[to]).getPoints(20);
          for (let p = 0; p < line.length - 1; p++) {
            for (const q of [p, p + 1]) {
              webPoints.push(line[q].x, line[q].y, line[q].z);
              const tint = tints[from].clone().lerp(tints[to], q / (line.length - 1));
              webColors.push(tint.r, tint.g, tint.b);
            }
          }
        }
      });
      const webGeometry = new THREE.BufferGeometry();
      webGeometry.setAttribute("position", new THREE.Float32BufferAttribute(webPoints, 3));
      webGeometry.setAttribute("color", new THREE.Float32BufferAttribute(webColors, 3));
      const webMaterial = new THREE.LineBasicMaterial({
        vertexColors: true,
        transparent: true,
        opacity: 0.16,
        depthTest: false,
        depthWrite: false,
        blending: THREE.AdditiveBlending,
      });
      rim.add(new THREE.LineSegments(webGeometry, webMaterial));

      // --- The chosen tool's connections --------------------------------------
      const arcUniforms = { uTime: uniforms.uTime, uEnergy: uniforms.uEnergy, uIgnition: { value: 0 } };
      const arcs = buildArcs(arcUniforms, []);
      arcs.frustumCulled = false;
      rim.add(arcs);
      let arcsFor = -1;
      const drawArcs = (i: number) => {
        arcsFor = i;
        arcUniforms.uIgnition.value = 0;
        const arc = (from: number, to: number, radius: number): Arc => ({ from: anchors[from], to: anchors[to], fromTint: tints[from], toTint: tints[to], radius });
        arcs.geometry.dispose();
        arcs.geometry = arcsGeometry([
          ...tools[i].links.map((id) => arc(i, indexOf.get(id) ?? i, 0.026)),
          ...tools[i].incoming.map((id) => arc(indexOf.get(id) ?? i, i, 0.013)),
        ]);
      };

      // --- Which tool is at the mark ------------------------------------------
      /** Angle on the wheel's plane where the chosen tool comes to rest. */
      let mark = 0;
      let chosen = indexOf.get(activeRef.current) ?? 0;
      let speed = 0;
      /** The spin that puts the chosen tool at the mark; null while the wheel runs free. */
      let goal: number | null = null;
      /** How hard the wheel is drawn to its goal. */
      let pull = 4;
      let hovered = -1;
      const spin = uniforms.uSpin;
      const spinFor = (i: number) => {
        const angle = mark - i * slotAngle;
        return angle + Math.round((spin.value - angle) / TAU) * TAU;
      };
      const slotAt = (at: number) => ((Math.round((mark - at) / slotAngle) % slots) + slots) % slots;

      const labels = Array.from(labelLayer.children) as HTMLElement[];
      const moveLabel = labels.map((label) => labelMover(label));
      let states: ("active" | "linked" | "")[] = [];
      const choose = (i: number) => {
        chosen = i;
        const near = new Set([...tools[i].links, ...tools[i].incoming]);
        states = tools.map((tool, j) => (j === i ? "active" : near.has(tool.id) ? "linked" : ""));
        labels.forEach((label, j) => {
          label.dataset.state = states[j];
        });
        root.style.setProperty("--c", tools[i].hex);
      };

      // --- Layout -------------------------------------------------------------
      let beside = false;
      let tilt = 0;
      let distance = 0;
      /** Pixels per world unit at the hub. */
      let scale = 1;
      let bounds = { left: 0, right: 0 };
      let landing = { x: 0, y: 0 };
      let sizes: { w: number; h: number }[] = [];
      const layout = () => {
        const { width, height } = stage;
        const wasAt = mark;
        beside = window.matchMedia("(min-width: 1024px)").matches;
        mark = beside ? 0 : -Math.PI / 2;
        tilt = beside ? -0.66 : -0.5;
        const slot = (root.parentElement ?? root).getBoundingClientRect();
        const across = slot.width * (beside ? 0.8 : 0.79);
        scale = across / (RIM * 2);
        distance = height / scale / (2 * Math.tan((camera.fov * Math.PI) / 360));
        sparkSize.value = 26 * stage.pixelRatio * (across / 620);
        const box = root.getBoundingClientRect();
        const target = panel.current?.getBoundingClientRect();
        landing = target ? { x: target.left - box.left, y: target.top - box.top } : { x: width, y: height };
        bounds = { left: 6 - box.left, right: beside ? landing.x - 24 : window.innerWidth - 6 - box.left };
        sizes = labels.map((label) => ({ w: label.offsetWidth, h: label.offsetHeight }));
        // The mark moves when the panel does, and the wheel goes with it.
        spin.value += mark - wasAt;
        if (goal !== null) goal += mark - wasAt;
      };

      // --- Frame --------------------------------------------------------------
      let yaw = 0;
      let pitch = 0;
      const pointer = { x: 0, y: 0 };
      /** Seconds since the wheel started; the lamps come on over the first one. */
      let running = stage.canSpin ? 0 : Number.POSITIVE_INFINITY;
      const levels = tools.map(() => ({ size: 0, light: 0, label: 0 }));
      /** Where each lamp is, where its label is, and whether there was room for that. */
      const spots = tools.map(() => ({ x: 0, y: 0, left: 0, top: 0, free: false }));
      /** The tools in the order their labels get a place, and which choice and hover that was for. */
      const order = tools.map((_, i) => i);
      const rankedFor = { chosen: -1, hovered: -1 };
      const point = new THREE.Vector3();
      const hub = new THREE.Vector3();
      const project = (from: THREE.Vector3, matrix: THREE.Matrix4, to: { x: number; y: number }) => {
        point.copy(from).applyMatrix4(matrix).project(camera);
        to.x = ((point.x + 1) / 2) * stage.width;
        to.y = ((1 - point.y) / 2) * stage.height;
      };

      /** Moves everything toward its state by `dt` seconds; Infinity gets it there. */
      const settleBy = (dt: number) => {
        // At speed every lamp is lit; slowing down, the chosen one takes over.
        const focus = 1 - THREE.MathUtils.smoothstep(Math.abs(speed), 0.8, 3.2);
        const rate = Number.isFinite(dt) ? ease(9, dt) : 1;
        levels.forEach((level, i) => {
          const on = clamp((running - 0.15 - i * 0.022) / 0.3, 0, 1);
          const state = states[i];
          const base = tools[i].core ? 0.8 : 0.58;
          const size = state === "active" ? 1.7 : state === "linked" ? base * 1.35 : base * (1 - 0.22 * focus);
          const light = state ? 1 : 1 - 0.62 * focus;
          level.size += (size * (i === hovered ? 1.4 : 1) * on - level.size) * rate;
          level.light += ((i === hovered ? 1 : light) * on - level.light) * rate;
        });
      };

      const middle = { x: 0, y: 0 };
      const placeLabels = (dt: number) => {
        if (rankedFor.chosen !== chosen || rankedFor.hovered !== hovered) {
          rankedFor.chosen = chosen;
          rankedFor.hovered = hovered;
          order.sort((a, b) => rank(a) - rank(b));
        }
        project(hub.set(0, 0, 0), wheel.matrixWorld, middle);
        const rate = Number.isFinite(dt) ? ease(12, dt) : 1;
        for (const i of order) {
          const spot = spots[i];
          project(anchors[i], rim.matrixWorld, spot);
          const { w, h } = sizes[i];
          const away = Math.hypot(spot.x - middle.x, spot.y - middle.y) || 1;
          const dx = (spot.x - middle.x) / away;
          const dy = (spot.y - middle.y) / away;
          const gap = i === chosen ? (beside ? 26 : 20) : beside ? 13 : 9;
          const left = clamp(spot.x + dx * (gap + w / 2) - w / 2, bounds.left, bounds.right - w);
          const top = spot.y + dy * (gap + h / 2) - h / 2;
          spot.left = left;
          spot.top = top;
          // Those before it in the order have had their pick.
          spot.free = true;
          for (const j of order) {
            if (j === i) break;
            const other = spots[j];
            const size = sizes[j];
            if (other.free && left - 3 < other.left + size.w + 3 && left + w + 3 > other.left - 3 && top - 1 < other.top + size.h + 1 && top + h + 1 > other.top - 1) {
              spot.free = false;
              break;
            }
          }
          const level = levels[i];
          level.label += ((spot.free ? 1 : 0) - level.label) * rate;
          moveLabel[i](left, top, level.label * clamp(level.light * 1.6, 0, 1));
        }
      };
      const rank = (i: number) => {
        if (i === chosen) return 0;
        if (i === hovered) return 1;
        return (states[i] ? 2 : tools[i].core ? 3 : 4) + i / 1000;
      };

      let beamPlace = "";
      const placeBeam = () => {
        const { left, top } = spots[chosen];
        const { w, h } = sizes[chosen];
        const grown = arcsFor === chosen ? arcUniforms.uIgnition.value : 0;
        const [x, y, length] = beside
          ? [left + w + 6, top + h / 2, landing.x - left - w - 6]
          : [left + w / 2, top + h + 4, landing.y - top - h - 4];
        const place = `translate3d(${x.toFixed(1)}px, ${y.toFixed(1)}px, 0) ${beside ? "" : "rotate(90deg)"} scaleX(${(Math.max(length, 0) * clamp(grown * 1.6, 0, 1)).toFixed(2)})`;
        if (place === beamPlace) return;
        beamPlace = place;
        beam.style.transform = place;
        beam.style.opacity = grown > 0 ? "1" : "0";
      };

      let lastDt = Number.POSITIVE_INFINITY;
      const draw = () => {
        if (!stage.canSpin) {
          speed = 0;
          spin.value = spinFor(chosen);
          if (arcsFor !== chosen) drawArcs(chosen);
          arcUniforms.uIgnition.value = 1;
          lastDt = Number.POSITIVE_INFINITY;
          settleBy(lastDt);
        }
        wheel.rotation.set(tilt + pitch, yaw, 0);
        camera.position.set(0, 0, distance);
        rim.rotation.z = spin.value;
        levels.forEach((level, i) => setLamp(i, Math.max(LAMP_SIZE * level.size, 0.001), level.light));
        scene.updateMatrixWorld();
        camera.updateMatrixWorld();
        placeLabels(lastDt);
        placeBeam();
        renderer.render(scene, camera);
      };

      let grip: { id: number; angle: number; at: number; x: number; y: number; moved: boolean } | null = null;
      let changedAt = 0;

      const step = (dt: number, now: number) => {
        if (grip?.moved) {
          speed *= Math.exp(-9 * dt);
        } else if (goal !== null) {
          // Two smaller steps keep the spring steady on a slow frame.
          for (let half = 0; half < 2; half++) {
            speed += (pull * (goal - spin.value) - 1.8 * Math.sqrt(pull) * speed) * (dt / 2);
            spin.value += speed * (dt / 2);
          }
        } else if (!grip) {
          speed *= Math.exp(-FRICTION * dt);
          spin.value += speed * dt;
          if (Math.abs(speed) < CATCH_SPEED) stopOn(slotAt(spin.value + speed * 0.3));
        }
        // Turned by hand, it calls out each tool that passes the mark.
        if (goal === null && now - changedAt > 90 && Math.abs(speed) < 6) {
          const passing = slotAt(spin.value);
          if (passing !== chosen) {
            changedAt = now;
            choose(passing);
            onSelect(tools[passing].id);
          }
        }
        const slow = Math.abs(speed) < ARC_SPEED && running > 0.9;
        if (slow && arcsFor !== chosen) drawArcs(chosen);
        const grown = arcUniforms.uIgnition;
        grown.value = clamp(grown.value + (slow && arcsFor === chosen ? dt / 0.75 : -dt / 0.2), 0, 1);

        running += dt;
        uniforms.uTime.value += dt;
        uniforms.uEnergy.value += (clamp(Math.abs(speed) / 5, 0, 1) - uniforms.uEnergy.value) * Math.min(dt * 5, 1);
        yaw += (pointer.x * 0.07 - yaw) * ease(3, dt);
        pitch += (pointer.y * 0.05 - pitch) * ease(3, dt);
        settleBy(dt);
        lastDt = dt;
        draw();
      };

      /** Lets the wheel come to rest with this tool at the mark. */
      const stopOn = (i: number) => {
        pull = 22;
        goal = spinFor(i);
        if (i === chosen) return;
        choose(i);
        onSelect(tools[i].id);
      };

      showRef.current = (id) => {
        const i = indexOf.get(id) ?? 0;
        if (i === chosen) return;
        choose(i);
        pull = 22;
        goal = spinFor(i);
        if (!stage.canSpin) draw();
      };

      // --- Input --------------------------------------------------------------
      /** The lamp or label under the pointer, or -1. */
      const lampUnder = (event: PointerEvent, box: DOMRect) => {
        const x = event.clientX - box.left;
        const y = event.clientY - box.top;
        let best = -1;
        let reach = event.pointerType === "mouse" ? 22 : 32;
        spots.forEach((spot, i) => {
          const { w, h } = sizes[i];
          const onLabel = levels[i].label > 0.5 && x > spot.left - 4 && x < spot.left + w + 4 && y > spot.top - 4 && y < spot.top + h + 4;
          const far = onLabel ? 0 : Math.hypot(spot.x - x, spot.y - y);
          if (far < reach) {
            reach = far;
            best = i;
          }
        });
        return best;
      };

      root.addEventListener(
        "pointerdown",
        (event) => {
          if (event.button !== 0 || !event.isPrimary) return;
          const at = pointOnWheel(event, root.getBoundingClientRect(), camera, wheel);
          if (!at || at.radius > RIM * 1.45) return;
          grip = { id: event.pointerId, angle: at.angle, at: event.timeStamp, x: event.clientX, y: event.clientY, moved: false };
        },
        { signal },
      );
      window.addEventListener(
        "pointermove",
        (event) => {
          const box = root.getBoundingClientRect();
          if (!grip) {
            const inside = event.pointerType === "mouse" && root.contains(event.target as Node);
            hovered = inside ? lampUnder(event, box) : -1;
            root.toggleAttribute("data-over", hovered >= 0);
            pointer.x = inside ? clamp(((event.clientX - box.left) / box.width) * 2 - 1, -1, 1) : 0;
            pointer.y = inside ? clamp(((event.clientY - box.top) / box.height) * 2 - 1, -1, 1) : 0;
            return;
          }
          if (event.pointerId !== grip.id || !stage.running) return;
          if (!grip.moved) {
            const dx = event.clientX - grip.x;
            const dy = event.clientY - grip.y;
            if (Math.hypot(dx, dy) < 6) return;
            // A finger going up or down is scrolling the page, and the browser
            // only says so after a few more of these.
            if (event.pointerType === "touch" && Math.abs(dy) > Math.abs(dx)) {
              grip = null;
              return;
            }
            grip.moved = true;
            goal = null;
            hovered = -1;
            root.dataset.grabbing = "";
          }
          const at = pointOnWheel(event, box, camera, wheel);
          if (!at) return;
          const dt = Math.max(event.timeStamp - grip.at, 8) / 1000;
          const limit = MAX_SPEED * 1.6 * dt;
          const turn = clamp(turnBetween(grip.angle, at.angle), -limit, limit);
          spin.value += turn;
          speed = clamp(speed + (turn / dt - speed) * 0.45, -MAX_SPEED, MAX_SPEED);
          grip.angle = at.angle;
          grip.at = event.timeStamp;
        },
        { signal, passive: true },
      );
      const release = (event: PointerEvent) => {
        if (event.pointerId !== grip?.id) return;
        const { moved } = grip;
        grip = null;
        delete root.dataset.grabbing;
        if (moved) {
          if (Math.abs(speed) < CATCH_SPEED) stopOn(slotAt(spin.value + speed * 0.3));
        } else if (event.type === "pointerup") {
          const i = lampUnder(event, root.getBoundingClientRect());
          if (i < 0) return;
          stopOn(i);
          if (!stage.canSpin) draw();
        }
      };
      window.addEventListener("pointerup", release, { signal });
      window.addEventListener("pointercancel", release, { signal });

      choose(chosen);
      // It arrives turning, and comes to rest on the first tool.
      spin.value = spinFor(chosen) - 5;
      goal = spin.value + 5;

      // The panel's height changes with its tool, and the copy above can wrap.
      const resized = new ResizeObserver(() => stage.refresh());
      if (root.parentElement) resized.observe(root.parentElement);
      void document.fonts.ready.then(() => {
        if (!signal.aborted) stage.refresh();
      });

      return {
        layout,
        draw,
        step,
        settle: () => {
          running = Number.POSITIVE_INFINITY;
        },
        dispose: () => {
          showRef.current = null;
          resized.disconnect();
          arcs.geometry.dispose();
          arcs.material.dispose();
          webGeometry.dispose();
          webMaterial.dispose();
          delete root.dataset.grabbing;
          root.removeAttribute("data-over");
          dispose();
        },
      };
    });
  }, [onSelect, onState, panel, reducedMotion, tools]);

  return (
    <div ref={rootRef} aria-hidden="true" className={cn(styles.dial, "select-none touch-pan-y touch-pinch-zoom", className)}>
      <div ref={beamRef} className={styles.beam} />
      <div ref={labelsRef} className="absolute inset-0">
        {tools.map((tool) => (
          <span key={tool.id} className={styles.label} style={{ "--l": tool.hex } as React.CSSProperties}>
            {tool.short}
          </span>
        ))}
      </div>
    </div>
  );
}
