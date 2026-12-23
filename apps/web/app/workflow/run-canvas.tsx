"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { arcTint, SPECTRUM } from "@/components/home/wheel-scene";
import { openStage, type WheelState } from "@/components/home/wheel-stage";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { AGENTS, CUT, HOOPS, JOIN, MERGE, middle, PLANS, place, ramp, SPLIT, STAGES, spread, type Track } from "./run-path";

/**
 * The marble run on /workflow. An idea rolls in and becomes four plans; the best
 * of them rolls on to be cut into beads, one at a time; eight agents carry those
 * through the hoops; and what they carry builds up into something that ships.
 * Everything here is a function of the time, so any frame can be drawn alone.
 */

/** Stages per second. */
const PACE = 0.34;
/** Stages between one idea and the next. */
const APART = 1.95;
/** How long the cutting takes, in stages of travel. */
const CUTTING = 1.3;
/** The plans leave one after another, this far apart. */
const PLAN_GAP = 0.07;
const TASKS = 24;
/** A task is a 24th of the plan it was cut from, so the big one is their size put together. */
const TASK_SIZE = 0.165;
const WHOLE_SIZE = TASK_SIZE * Math.cbrt(TASKS);
const PER_BATCH = 3 + PLANS + TASKS;
const MAX_BATCHES = 8;

const TINTS = ["#19dfe8", "#4d7dff", "#a05cff", "#ff57bd", "#ffa52e"].map(arcTint);
const AGENT_TINTS = Array.from({ length: AGENTS }, (_, lane) => {
  const at = (lane / (AGENTS - 1)) * (TINTS.length - 1);
  const from = Math.min(Math.floor(at), TINTS.length - 2);
  return TINTS[from].clone().lerp(TINTS[from + 1], at - from);
});
const PEARL = new THREE.Color(0.92, 0.95, 1);

const HUES = /* glsl */ `
  uniform vec3 uHues[5];
  vec3 spectrum(float t) {
    t = fract(t) * 5.0;
    vec3 c = mix(uHues[0], uHues[1], smoothstep(0.0, 1.0, t));
    c = mix(c, uHues[2], smoothstep(1.0, 2.0, t));
    c = mix(c, uHues[3], smoothstep(2.0, 3.0, t));
    c = mix(c, uHues[4], smoothstep(3.0, 4.0, t));
    return mix(c, uHues[0], smoothstep(4.0, 5.0, t));
  }
  // The canvas sits over the page, so dark areas must stay see-through.
  vec4 overPage(vec3 col) {
    float cover = clamp(max(col.r, max(col.g, col.b)), 0.0, 1.0);
    return vec4(col / max(cover, 0.001), cover);
  }
`;

const BEAD_VERTEX = /* glsl */ `
  attribute vec4 aPlace;
  attribute vec4 aTint;
  attribute float aGlow;
  varying vec3 vNormal;
  varying vec3 vTint;
  varying float vMixed;
  varying float vGlow;
  void main() {
    vNormal = normalize(normalMatrix * normal);
    vTint = aTint.rgb;
    vMixed = aTint.a;
    vGlow = aGlow;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(aPlace.xyz + position * aPlace.w, 1.0);
  }
`;

// Polished glass, lit by a wide lamp overhead and a coloured one underneath.
const BEAD_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec3 vNormal;
  varying vec3 vTint;
  varying float vMixed;
  varying float vGlow;
  uniform float uTime;
  ${HUES}
  void main() {
    vec3 n = normalize(vNormal);
    vec3 swirl = spectrum(n.y * 0.34 + n.x * 0.22 + 0.35 + sin(n.x * 3.0 + n.y * 2.0 + uTime * 0.7) * 0.07);
    vec3 tint = mix(vTint, swirl, vMixed);
    float facing = max(n.z, 0.0);
    float edge = pow(1.0 - facing, 2.6);
    float top = smoothstep(-0.7, 1.0, n.y * 0.75 + n.z * 0.35 - n.x * 0.25);

    // Light deepens as it goes through coloured glass, so the dark side is richer, not greyer.
    vec3 deep = pow(tint, vec3(2.1));
    vec3 col = mix(deep * 0.3, tint * 0.8 + deep * 0.25, top);
    col += mix(deep, tint, 0.35) * edge * 1.1;
    // The light that has gone through it, pooling at the bottom.
    col += deep * pow(max(dot(n, normalize(vec3(0.25, -0.85, 0.45))), 0.0), 3.0) * 0.9;

    vec3 r = reflect(vec3(0.0, 0.0, -1.0), n);
    float lamp = smoothstep(0.42, 0.56, r.y) * smoothstep(0.98, 0.86, r.y) * smoothstep(0.62, 0.44, abs(r.x + 0.22));
    col += vec3(1.0) * lamp * 0.85;
    float pin = pow(max(dot(n, normalize(vec3(-0.42, 0.55, 0.72))), 0.0), 60.0);
    col += vec3(1.0) * pin * 0.7;

    col += (tint * 0.75 + 0.12) * vGlow * (0.35 + 0.65 * facing);
    gl_FragColor = vec4(1.0 - exp(-col * 1.55), 1.0);
  }
`;

const HALO_VERTEX = /* glsl */ `
  attribute vec4 aPlace;
  attribute vec4 aTint;
  attribute float aGlow;
  varying vec2 vAt;
  varying vec3 vTint;
  varying float vGlow;
  void main() {
    vAt = position.xy;
    vTint = mix(aTint.rgb, vec3(0.72, 0.5, 1.0), aTint.a);
    vGlow = aGlow;
    vec4 mv = modelViewMatrix * vec4(aPlace.xyz, 1.0);
    mv.xy += position.xy * aPlace.w * 3.4;
    gl_Position = projectionMatrix * mv;
  }
`;

const HALO_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec2 vAt;
  varying vec3 vTint;
  varying float vGlow;
  ${HUES}
  void main() {
    float d = length(vAt);
    if (d > 1.0) discard;
    float light = pow(1.0 - d, 2.6) * (0.55 + vGlow * 1.5);
    gl_FragColor = overPage(vTint * light);
  }
`;

const RAIL_VERTEX = /* glsl */ `
  attribute vec3 aTint;
  attribute vec3 aRail;
  varying vec3 vTint;
  varying float vU;
  varying float vSide;
  varying float vAlone;
  varying float vDepth;
  void main() {
    vTint = aTint;
    vU = aRail.x;
    vSide = aRail.y;
    vAlone = aRail.z;
    vDepth = position.z;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const RAIL_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec3 vTint;
  varying float vU;
  varying float vSide;
  varying float vAlone;
  varying float vDepth;
  uniform float uHeads[${MAX_BATCHES}];
  uniform float uReach;
  uniform vec2 uEnds;
  uniform vec2 uLit;
  ${HUES}
  void main() {
    float d = abs(vSide);
    float core = exp(-d * d * 190.0);
    float glow = exp(-d * 6.0) * (1.0 - d);

    // Each batch lights the track it is on and leaves it glowing for a moment.
    float light = 0.0;
    for (int i = 0; i < ${MAX_BATCHES}; i++) {
      float behind = uHeads[i] - vU;
      light += smoothstep(-0.1, 0.05, behind) * exp(-max(behind, 0.0) * 1.15);
    }
    light = min(light, 1.2);

    float near = mix(0.28, 1.0, smoothstep(-1.4, 1.3, vDepth));
    float shown = smoothstep(uEnds.x, uEnds.x + 0.45, vU) * (1.0 - smoothstep(uEnds.y - 0.45, uEnds.y, vU));
    shown *= smoothstep(vU, vU + 0.3, uReach);
    float lit = 1.0 + uLit.y * 1.8 * exp(-pow((vU - uLit.x) / 0.42, 2.0));

    vec3 col = vTint * (core * (0.42 + 1.1 * light) + glow * (0.10 + 0.26 * light));
    col += vec3(1.0) * core * light * 0.28;
    gl_FragColor = overPage(col * near * vAlone * shown * lit);
  }
`;

const HOOP_VERTEX = /* glsl */ `
  varying vec2 vAt;
  void main() {
    vAt = uv;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const HOOP_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec2 vAt;
  uniform vec3 uTint;
  uniform float uPulse;
  uniform float uShown;
  uniform float uTime;
  ${HUES}
  void main() {
    float r = length(vAt - 0.5) * 2.0;
    if (r > 1.0) discard;
    float at = r / 0.8;
    float ring = exp(-pow((at - 1.0) / 0.016, 2.0)) * 1.3 + exp(-abs(at - 1.0) * 13.0) * 0.34;
    // A film across the hoop, like soap, that ripples as beads go through.
    float film = (1.0 - smoothstep(0.9, 1.0, at)) * (0.035 + uPulse * 0.10 * (0.5 + 0.5 * sin(at * 24.0 - uTime * 9.0)));
    vec3 col = uTint * (ring * (0.8 + uPulse * 0.9) + film) + vec3(1.0) * ring * uPulse * 0.22;
    gl_FragColor = overPage(col * uShown);
  }
`;

interface RunCanvasProps {
  className?: string;
  /** The box the five stages fill, lengthways on a desktop and top to bottom on a phone. */
  band: RefObject<HTMLElement | null>;
  /** The stage being pointed at, if there is one. */
  lit: RefObject<number | null>;
  onState: (state: WheelState) => void;
}

export default function RunCanvas({ className, band, lit, onState }: RunCanvasProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    const root = rootRef.current;
    if (!root) return;

    return openStage(root, { fov: 28, depth: true, reducedMotion, onState }, (stage) => {
      const { scene, camera, renderer, signal } = stage;
      const run = new THREE.Group();
      scene.add(run);

      const uniforms = {
        uHues: { value: SPECTRUM.map((rgb) => new THREE.Vector3(...rgb)) },
        uTime: { value: 0 },
        uHeads: { value: new Array<number>(MAX_BATCHES).fill(-99) },
        /** How far along the tracks have been drawn, as the page opens. */
        uReach: { value: 99 },
        uEnds: { value: new THREE.Vector2(0, STAGES) },
        uLit: { value: new THREE.Vector2(0, 0) },
      };
      const additive = { transparent: true, depthWrite: false, blending: THREE.AdditiveBlending, side: THREE.DoubleSide } as const;

      // --- Beads ------------------------------------------------------------
      const count = MAX_BATCHES * PER_BATCH;
      const places = new THREE.InstancedBufferAttribute(new Float32Array(count * 4), 4).setUsage(THREE.DynamicDrawUsage);
      const tints = new THREE.InstancedBufferAttribute(new Float32Array(count * 4), 4).setUsage(THREE.DynamicDrawUsage);
      const glows = new THREE.InstancedBufferAttribute(new Float32Array(count), 1).setUsage(THREE.DynamicDrawUsage);
      const instanced = (shape: THREE.BufferGeometry) => {
        const geometry = new THREE.InstancedBufferGeometry();
        geometry.index = shape.index;
        geometry.setAttribute("position", shape.getAttribute("position"));
        geometry.setAttribute("normal", shape.getAttribute("normal"));
        geometry.setAttribute("aPlace", places);
        geometry.setAttribute("aTint", tints);
        geometry.setAttribute("aGlow", glows);
        return geometry;
      };
      const beads = new THREE.Mesh(
        instanced(new THREE.SphereGeometry(1, 36, 22)),
        new THREE.ShaderMaterial({ uniforms, vertexShader: BEAD_VERTEX, fragmentShader: BEAD_FRAGMENT }),
      );
      const halos = new THREE.Mesh(
        instanced(new THREE.PlaneGeometry(2, 2)),
        new THREE.ShaderMaterial({ ...additive, uniforms, vertexShader: HALO_VERTEX, fragmentShader: HALO_FRAGMENT }),
      );

      // --- Tracks -----------------------------------------------------------
      const rails = new THREE.Mesh(
        new THREE.BufferGeometry(),
        new THREE.ShaderMaterial({ ...additive, uniforms, vertexShader: RAIL_VERTEX, fragmentShader: RAIL_FRAGMENT }),
      );
      /** Draws the tracks again for a run whose stages are `length` apart. */
      const layRails = (length: number) => {
        const SAMPLES = 190;
        const HALF = 0.2;
        const position: number[] = [];
        const tint: number[] = [];
        const rail: number[] = [];
        const index: number[] = [];
        const { x: from, y: to } = uniforms.uEnds.value;
        const lay = (track: Track, lane: number, lanes: number, start: number, end: number, color: THREE.Color) => {
          for (let i = 0; i <= SAMPLES; i++) {
            const u = start + ((end - start) * i) / SAMPLES;
            const [across, depth] = place(track, lane, u);
            const [ahead] = place(track, lane, u + 0.01);
            // A flat ribbon facing you, wide enough to hold its own glow.
            const slope = (ahead - across) / (0.01 * length);
            const across1 = 1 / Math.hypot(1, slope);
            const along1 = -slope * across1;
            // Tracks that run on top of each other share the light of one.
            const alone = Math.max(ramp(0, 0.35, spread(track, u)), 1.7 / lanes);
            for (const side of [-1, 1]) {
              position.push((u - STAGES / 2) * length + along1 * side * HALF, across + across1 * side * HALF, depth);
              tint.push(color.r, color.g, color.b);
              rail.push(u, side, alone);
            }
            if (i < SAMPLES) {
              const at = position.length / 3 - 2;
              index.push(at, at + 1, at + 2, at + 2, at + 1, at + 3);
            }
          }
        };
        for (let i = 0; i < PLANS; i++) lay("plan", i, PLANS, from, CUT, TINTS[i]);
        for (let i = 0; i < AGENTS; i++) lay("agent", i, AGENTS, CUT, to, AGENT_TINTS[i]);
        rails.geometry.dispose();
        rails.geometry = new THREE.BufferGeometry();
        rails.geometry.setAttribute("position", new THREE.Float32BufferAttribute(position, 3));
        rails.geometry.setAttribute("aTint", new THREE.Float32BufferAttribute(tint, 3));
        rails.geometry.setAttribute("aRail", new THREE.Float32BufferAttribute(rail, 3));
        rails.geometry.setIndex(index);
      };

      // --- Hoops ------------------------------------------------------------
      const hoops = HOOPS.map((_, i) => {
        const hoop = new THREE.Mesh(
          new THREE.PlaneGeometry(4.3, 4.3),
          new THREE.ShaderMaterial({
            ...additive,
            uniforms: { ...uniforms, uTint: { value: arcTint(i ? "#ffb04a" : "#ff57bd") }, uPulse: { value: 0 }, uShown: { value: 1 } },
            vertexShader: HOOP_VERTEX,
            fragmentShader: HOOP_FRAGMENT,
          }),
        );
        // Turned a little towards you, so it's a hoop and not a line.
        hoop.rotation.y = 0.88;
        return hoop;
      });

      const parts = [beads, halos, rails, ...hoops];
      parts.forEach((part, i) => {
        part.frustumCulled = false;
        part.renderOrder = i;
        run.add(part);
      });

      // --- Layout -----------------------------------------------------------
      let length = 0;
      let batches = 1;
      const pose = { x: 0, y: 0, distance: 20 };
      const layout = () => {
        const { width, height } = stage;
        const box = root.getBoundingClientRect();
        const fill = band.current?.getBoundingClientRect() ?? box;
        const upright = fill.height > fill.width;
        const [long, wide] = upright ? [fill.height, fill.width] : [fill.width, fill.height];
        const pixels = long / STAGES;
        // Pixels to one unit: the widest part of the run and its glow just fit,
        // and a short run is a thin one, or its bends would be too sharp.
        const scale = Math.min(wide / 4, pixels / 2.1);
        pose.x = (fill.left + fill.width / 2 - box.left - width / 2) / scale;
        pose.y = (height / 2 - (fill.top + fill.height / 2 - box.top)) / scale;
        pose.distance = height / scale / (2 * Math.tan((camera.fov * Math.PI) / 360));
        run.rotation.z = upright ? -Math.PI / 2 : 0;

        // Lengthways it runs off both sides of the screen. Upright it fades out
        // before it reaches the text above it.
        const before = upright ? 0.3 : (fill.left - box.left) / pixels + 0.35;
        const after = upright ? 0.42 : (box.right - fill.right) / pixels + 0.35;
        const from = -before;
        const to = STAGES + after;
        if (Math.abs(length - pixels / scale) > 0.001 || uniforms.uEnds.value.x !== from || uniforms.uEnds.value.y !== to) {
          length = pixels / scale;
          uniforms.uEnds.value.set(from, to);
          layRails(length);
          HOOPS.forEach((u, i) => hoops[i].position.set((u - STAGES / 2) * length, middle(u), 0));
        }
        batches = Math.min(Math.ceil((to - from + CUTTING + PLAN_GAP * PLANS) / APART), MAX_BATCHES);
      };

      // --- Frame ------------------------------------------------------------
      const pointer = { x: 0, y: 0 };
      let yaw = 0;
      let pitch = 0;
      /** A still run is caught with something going on in every stage. */
      let clock = 2.55 / PACE;
      let used = 0;
      if (stage.canSpin) uniforms.uReach.value = -2;

      const put = (track: Track, lane: number, u: number, size: number, tint: THREE.Color, mixed: number, glow: number) => {
        const { x: from, y: to } = uniforms.uEnds.value;
        const shown = ramp(from, from + 0.3, u) * (1 - ramp(to - 0.3, to, u)) * ramp(u, u + 0.25, uniforms.uReach.value);
        if (size * shown < 0.01) return;
        const [across, depth] = place(track, lane, u);
        places.setXYZW(used, (u - STAGES / 2) * length, across, depth, size * shown);
        tints.setXYZW(used, tint.r, tint.g, tint.b, mixed);
        glows.setX(used, glow);
        used += 1;
      };

      const drawBatch = (head: number, pulses: number[]) => {
        // The idea, giving itself away to the four plans.
        put("plan", 0, Math.min(head, SPLIT), 0.32 * Math.cbrt(1 - ramp(SPLIT, SPLIT + PLAN_GAP * PLANS, head)), PEARL, 0, 0.7);
        for (let i = 0; i < PLANS; i++) {
          const u = head - i * PLAN_GAP;
          if (u > SPLIT && u < MERGE) put("plan", i, u, 0.27 * ramp(SPLIT, SPLIT + 0.1, u), TINTS[i], 0, 0.35);
        }

        // The merged plan stops at the cutter and gets smaller as beads come off it.
        const at = head - PLAN_GAP * (PLANS - 1);
        const cut = Math.min(Math.max((at - CUT) / CUTTING, 0), 1);
        if (head > MERGE) {
          put("plan", 0, Math.min(Math.max(at, MERGE), CUT), WHOLE_SIZE * Math.cbrt(ramp(MERGE, MERGE + PLAN_GAP * PLANS, head) * (1 - cut)), PEARL, 1, 0.3);
        }

        for (let task = 0; task < TASKS; task++) {
          const gone = at - CUT - (task / TASKS) * CUTTING;
          if (gone <= 0) continue;
          // Some agents are quicker than others, but they all get there.
          const way = Math.min(gone / (JOIN - CUT), 1);
          const u = CUT + gone + 0.15 * Math.sin(Math.PI * way) * Math.sin(task * 2.3 + gone * 2.2);
          if (u >= JOIN) continue;
          const lane = (task * 5) % AGENTS;
          let flash = 0;
          HOOPS.forEach((hoop, i) => {
            const near = Math.exp(-(((u - hoop) / 0.055) ** 2));
            flash = Math.max(flash, near);
            pulses[i] = Math.max(pulses[i], near);
          });
          const passed = ramp(HOOPS[0] - 0.05, HOOPS[1] + 0.05, u);
          put("agent", lane, u, TASK_SIZE * ramp(0, 0.12, gone), AGENT_TINTS[lane], 0, 0.1 + passed * 0.45 + flash * 0.6);
        }

        // Everything the agents finished, built up again and rolled out.
        const joined = Math.min(Math.max((at - JOIN) / CUTTING, 0), 1);
        if (joined > 0) put("agent", 0, Math.max(at - CUTTING, JOIN), WHOLE_SIZE * Math.cbrt(joined), PEARL, 1, 0.75);
      };

      const draw = () => {
        run.position.set(pose.x, pose.y, 0);
        const upright = run.rotation.z !== 0;
        run.rotation.x = upright ? 0 : pitch;
        run.rotation.y = yaw;
        camera.position.set(0, 0, pose.distance);

        used = 0;
        const pulses = HOOPS.map(() => 0);
        const from = uniforms.uEnds.value.x;
        uniforms.uTime.value = clock;
        for (let i = 0; i < MAX_BATCHES; i++) {
          const head = i < batches ? from + ((clock * PACE + i * APART) % (batches * APART)) : -99;
          uniforms.uHeads.value[i] = head;
          if (i < batches) drawBatch(head, pulses);
        }
        hoops.forEach((hoop, i) => {
          const { uPulse, uShown } = hoop.material.uniforms;
          uPulse.value += (pulses[i] - uPulse.value) * 0.25;
          uShown.value = ramp(HOOPS[i], HOOPS[i] + 0.4, uniforms.uReach.value);
        });
        beads.geometry.instanceCount = used;
        halos.geometry.instanceCount = used;
        for (const attribute of [places, tints, glows]) attribute.needsUpdate = true;
        renderer.render(scene, camera);
      };

      // The text above can change height without the hero doing so, as when the fonts arrive.
      const resized = new ResizeObserver(() => stage.refresh());
      if (band.current) resized.observe(band.current);

      window.addEventListener(
        "pointermove",
        (event) => {
          if (event.pointerType !== "mouse") return;
          pointer.x = (event.clientX / window.innerWidth) * 2 - 1;
          pointer.y = (event.clientY / window.innerHeight) * 2 - 1;
        },
        { signal, passive: true },
      );

      return {
        layout,
        draw,
        step: (dt) => {
          clock += dt;
          uniforms.uReach.value += dt * 4.5;
          const ease = 1 - Math.exp(-3 * dt);
          yaw += (pointer.x * 0.07 - yaw) * ease;
          pitch += (pointer.y * 0.16 - pitch) * ease;
          const focus = uniforms.uLit.value;
          if (lit.current !== null) focus.x = lit.current + 0.5;
          focus.y += ((lit.current === null ? 0 : 1) - focus.y) * (1 - Math.exp(-9 * dt));
          draw();
        },
        settle: () => {
          uniforms.uReach.value = 99;
        },
        dispose: () => {
          resized.disconnect();
          for (const part of parts) {
            part.geometry.dispose();
            part.material.dispose();
          }
        },
      };
    });
  }, [band, lit, onState, reducedMotion]);

  return <div ref={rootRef} className={className} />;
}
