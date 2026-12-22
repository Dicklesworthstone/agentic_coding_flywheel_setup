"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { cn } from "@/lib/utils";
import { WHEEL_TOOLS } from "./wheel-tools";

/**
 * The landing page's flywheel: a tilted disc of light with the ten core tools
 * riding its rim and energy arcing between them. It behaves like a real one.
 * It spins up on load, scrolling and flicking add speed, and it coasts back
 * down to a slow idle.
 *
 * - DPR is capped, and drops once if the first two seconds run slow.
 * - The loop stops while the hero is off screen or the tab is hidden.
 * - Reduced motion gets one still frame.
 * - Without WebGL nothing renders and the CSS poster behind it stays.
 */

const TAU = Math.PI * 2;
/** Idle speed in radians per second: about one and a half turns a minute. */
const IDLE = 0.15;
const LAUNCH_SPEED = 3.4;
const MAX_SPEED = 9;
/** Fraction of the extra speed lost per second. */
const FRICTION = 0.62;
const RIM = 5;

const DISC_VERTEX = /* glsl */ `
  varying vec2 vPos;
  void main() {
    vPos = position.xy / ${RIM.toFixed(1)};
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const DISC_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec2 vPos;
  uniform float uSpin;
  uniform float uEnergy;
  uniform float uTime;

  float hash(vec3 p) {
    p = fract(p * 0.3183099 + vec3(0.1, 0.2, 0.3));
    p *= 17.0;
    return fract(p.x * p.y * p.z * (p.x + p.y + p.z));
  }
  float noise(vec3 x) {
    vec3 i = floor(x);
    vec3 f = fract(x);
    f = f * f * (3.0 - 2.0 * f);
    return mix(
      mix(mix(hash(i), hash(i + vec3(1, 0, 0)), f.x),
          mix(hash(i + vec3(0, 1, 0)), hash(i + vec3(1, 1, 0)), f.x), f.y),
      mix(mix(hash(i + vec3(0, 0, 1)), hash(i + vec3(1, 0, 1)), f.x),
          mix(hash(i + vec3(0, 1, 1)), hash(i + vec3(1, 1, 1)), f.x), f.y),
      f.z);
  }

  // The site's own spectrum, wrapped into a colour wheel.
  vec3 spectrum(float t) {
    t = fract(t) * 5.0;
    vec3 cyan = vec3(0.02, 0.86, 0.92);
    vec3 blue = vec3(0.24, 0.50, 1.00);
    vec3 violet = vec3(0.58, 0.28, 1.00);
    vec3 magenta = vec3(1.00, 0.25, 0.72);
    vec3 amber = vec3(1.00, 0.62, 0.18);
    vec3 c = mix(cyan, blue, smoothstep(0.0, 1.0, t));
    c = mix(c, violet, smoothstep(1.0, 2.0, t));
    c = mix(c, magenta, smoothstep(2.0, 3.0, t));
    c = mix(c, amber, smoothstep(3.0, 4.0, t));
    return mix(c, cyan, smoothstep(4.0, 5.0, t));
  }

  // Long filaments: slow variation along the orbit, fast variation across it.
  float filaments(float r, float a, float along, float across) {
    return noise(vec3(cos(a) * along, sin(a) * along, r * across));
  }

  // A light running round a track, bright at the head with a tail behind it.
  float comet(float r, float a, float track, float width, float head, float tail) {
    float behind = mod(head - a, ${TAU.toFixed(6)});
    float ahead = ${TAU.toFixed(6)} - behind;
    float along = max(exp(-behind * tail) - 0.0002, exp(-ahead * 16.0));
    float d = abs(r - track);
    return along * (exp(-d * d / (width * width)) + 0.16 * exp(-d * 24.0));
  }

  void main() {
    float r = length(vPos);
    if (r > 1.35) discard;
    float a = atan(vPos.y, vPos.x);

    // Inner orbits run faster, like anything that orbits.
    float shear = uSpin * (0.55 + 0.75 / (0.45 + r));
    float f1 = filaments(r, a - shear, 1.5, 24.0);
    float f2 = filaments(r, a - shear * 1.18, 2.6, 62.0);
    float f3 = filaments(r, a - shear * 0.8, 4.5, 120.0);
    float haze = noise(vec3(cos(a - shear * 0.5) * 1.3, sin(a - shear * 0.5) * 1.3, r * 5.0));

    float body = smoothstep(0.2, 0.52, r) * (1.0 - smoothstep(0.9, 1.04, r));
    float light = body * (0.10 + 0.20 * haze + 0.85 * pow(f1, 3.0) + 1.5 * pow(f2, 5.0) + 0.9 * pow(f3, 7.0));
    light *= 0.62 + 0.55 * smoothstep(0.35, 0.95, r);

    // The rim and two inner tracks.
    float rim = exp(-pow((r - 1.0) / 0.0065, 2.0)) * 1.25 + 0.30 * exp(-abs(r - 1.0) * 26.0);
    rim += 0.40 * exp(-pow((r - 0.72) / 0.0035, 2.0));
    rim += 0.32 * exp(-pow((r - 0.44) / 0.003, 2.0));

    float runners = 0.0;
    runners += comet(r, a, 1.0, 0.013, uSpin * 1.9, 1.5);
    runners += comet(r, a, 1.0, 0.013, uSpin * 1.9 + 2.09, 1.5);
    runners += comet(r, a, 1.0, 0.013, uSpin * 1.9 + 4.19, 1.5);
    runners += 0.8 * comet(r, a, 0.72, 0.009, uSpin * 2.8 + 1.0, 1.9);
    runners += 0.8 * comet(r, a, 0.72, 0.009, uSpin * 2.8 + 4.1, 1.9);
    runners += 0.8 * comet(r, a, 0.44, 0.008, uSpin * 4.2, 2.2);

    // One side of the disc sits in brighter light, which gives it its volume.
    float shade = 0.74 + 0.5 * cos(a - 0.7);

    vec3 tint = spectrum(a / ${TAU.toFixed(6)} + 0.42 + r * 0.10);
    vec3 col = tint * light * shade * (1.35 + uEnergy * 1.3);
    col += tint * rim * (0.75 + 0.45 * shade);
    col += mix(tint, vec3(1.0), 0.55) * runners * (1.25 + uEnergy);

    // The hub's glow spilling onto the inner disc.
    col += vec3(0.10, 0.75, 0.90) * exp(-r * 7.5) * (0.75 + 0.12 * sin(uTime * 1.6));

    // Halo beyond the rim.
    col += tint * 0.24 * exp(-max(r - 1.0, 0.0) * 9.0) * step(1.0, r) * (1.0 - smoothstep(1.2, 1.35, r));

    // Filmic roll-off, so hot areas bloom towards white instead of clipping.
    col = 1.0 - exp(-col * 1.5);
    // The canvas sits over the page, so dark areas must stay see-through.
    float cover = max(col.r, max(col.g, col.b));
    gl_FragColor = vec4(col / max(cover, 0.001), cover);
  }
`;

const ARC_VERTEX = /* glsl */ `
  varying vec2 vUv;
  void main() {
    vUv = uv;
    gl_Position = projectionMatrix * modelViewMatrix * vec4(position, 1.0);
  }
`;

const ARC_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec2 vUv;
  uniform float uTime;
  uniform float uPhase;
  uniform float uEnergy;
  uniform vec3 uFrom;
  uniform vec3 uTo;
  void main() {
    float ends = smoothstep(0.0, 0.10, vUv.x) * smoothstep(1.0, 0.90, vUv.x);
    float d = fract(uTime * (0.26 + uEnergy * 0.35) + uPhase) * 1.6 - vUv.x;
    float pulse = d > 0.0 ? exp(-d * 13.0) : exp(d * 90.0);
    vec3 col = mix(uFrom, uTo, vUv.x);
    gl_FragColor = vec4(col * (0.20 + pulse * 1.7) + vec3(pulse * pulse * 0.5), ends);
  }
`;

const SPARK_VERTEX = /* glsl */ `
  attribute vec4 aSeed;
  uniform float uTime;
  uniform float uSpin;
  uniform float uEnergy;
  uniform float uSize;
  varying float vLife;
  varying float vHue;
  void main() {
    float life = fract(uTime * (0.10 + aSeed.y * 0.16) + aSeed.x);
    float a = aSeed.z * ${TAU.toFixed(6)} + uSpin * 1.1;
    // Thrown off the rim along the tangent, then drifting up out of the plane.
    float throwBy = life * (0.7 + 2.3 * aSeed.y) * (1.0 + uEnergy * 1.4);
    vec2 radial = vec2(cos(a), sin(a));
    vec2 tangent = vec2(-radial.y, radial.x);
    vec3 p = vec3(radial * ${RIM.toFixed(1)} * (0.985 + aSeed.w * 0.03) + (tangent * 0.8 + radial * 0.5) * throwBy, 0.0);
    p.z = (aSeed.w - 0.35) * life * 2.1;
    vec4 mv = modelViewMatrix * vec4(p, 1.0);
    gl_Position = projectionMatrix * mv;
    gl_PointSize = uSize * (0.35 + aSeed.w) * (1.0 - life * 0.6) / -mv.z;
    vLife = life;
    vHue = aSeed.z;
  }
`;

const SPARK_FRAGMENT = /* glsl */ `
  precision highp float;
  varying float vLife;
  varying float vHue;
  uniform vec3 uPalette[5];
  void main() {
    float d = length(gl_PointCoord - 0.5) * 2.0;
    if (d > 1.0) discard;
    vec3 c = uPalette[int(floor(vHue * 4.999))];
    float glow = pow(1.0 - d, 2.4);
    gl_FragColor = vec4(mix(c, vec3(1.0), glow * 0.6), glow * smoothstep(0.0, 0.06, vLife) * pow(1.0 - vLife, 1.5));
  }
`;

function glowTexture(): THREE.CanvasTexture {
  const size = 128;
  const canvas = document.createElement("canvas");
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("2D canvas context unavailable");
  const g = ctx.createRadialGradient(size / 2, size / 2, 0, size / 2, size / 2, size / 2);
  g.addColorStop(0, "rgba(255,255,255,1)");
  g.addColorStop(0.12, "rgba(255,255,255,0.95)");
  g.addColorStop(0.24, "rgba(255,255,255,0.38)");
  g.addColorStop(0.55, "rgba(255,255,255,0.09)");
  g.addColorStop(1, "rgba(255,255,255,0)");
  ctx.fillStyle = g;
  ctx.fillRect(0, 0, size, size);
  return new THREE.CanvasTexture(canvas);
}

/** The site's prompt mark, for the hub. */
function promptTexture(): THREE.CanvasTexture {
  const size = 256;
  const canvas = document.createElement("canvas");
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("2D canvas context unavailable");
  ctx.lineCap = "round";
  ctx.lineJoin = "round";
  ctx.strokeStyle = "#ffffff";
  ctx.shadowColor = "#4ff3ff";
  ctx.lineWidth = 17;
  for (const blur of [46, 22, 0]) {
    ctx.shadowBlur = blur;
    ctx.beginPath();
    ctx.moveTo(78, 84);
    ctx.lineTo(122, 128);
    ctx.lineTo(78, 172);
    ctx.moveTo(138, 174);
    ctx.lineTo(184, 174);
    ctx.stroke();
  }
  const texture = new THREE.CanvasTexture(canvas);
  texture.colorSpace = THREE.SRGBColorSpace;
  return texture;
}

/** Pairs of rim positions that trade energy, chosen so no two arcs overlap. */
const ARCS: readonly [number, number][] = [
  [0, 3], [1, 8], [2, 5], [3, 7], [4, 9], [6, 1], [7, 0], [5, 8],
];

interface FlywheelCanvasProps {
  className?: string;
  /** Text the wheel sits behind; rim labels fade out while they cross it. */
  avoid: RefObject<HTMLElement | null>;
  /** Shows the wheel's true speed, in turns per minute. */
  readout: RefObject<HTMLElement | null>;
  onReady: () => void;
}

export default function FlywheelCanvas({ className, avoid, readout, onReady }: FlywheelCanvasProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const labelsRef = useRef<HTMLDivElement>(null);

  useEffect(() => {
    const root = rootRef.current;
    const labelLayer = labelsRef.current;
    if (!root || !labelLayer) return;

    let renderer: THREE.WebGLRenderer;
    try {
      renderer = new THREE.WebGLRenderer({ antialias: true, alpha: true });
    } catch {
      return; // No WebGL: the poster behind this stays.
    }

    const controller = new AbortController();
    const { signal } = controller;
    const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
    const disposables: { dispose: () => void }[] = [];
    const keep = <T extends { dispose: () => void }>(item: T): T => {
      disposables.push(item);
      return item;
    };

    let pixelRatio = Math.min(window.devicePixelRatio, 1.75);
    renderer.setPixelRatio(pixelRatio);
    renderer.setClearColor(0x000000, 0);
    renderer.domElement.style.cssText = "position:absolute;inset:0;width:100%;height:100%";
    renderer.domElement.setAttribute("aria-hidden", "true");
    root.insertBefore(renderer.domElement, labelLayer);

    const scene = new THREE.Scene();
    const camera = new THREE.PerspectiveCamera(38, 1, 0.1, 100);
    const wheel = new THREE.Group();
    scene.add(wheel);

    const uniforms = {
      uTime: { value: 0 },
      uSpin: { value: 0.6 },
      uEnergy: { value: 0 },
    };

    const additive = {
      transparent: true,
      depthWrite: false,
      depthTest: false,
      blending: THREE.AdditiveBlending,
    } as const;

    const disc = new THREE.Mesh(
      keep(new THREE.PlaneGeometry(RIM * 2.72, RIM * 2.72)),
      keep(
        new THREE.ShaderMaterial({
          ...additive,
          side: THREE.DoubleSide,
          uniforms,
          vertexShader: DISC_VERTEX,
          fragmentShader: DISC_FRAGMENT,
        }),
      ),
    );
    wheel.add(disc);

    // Everything bolted to the rim turns together.
    const rim = new THREE.Group();
    wheel.add(rim);
    const glow = keep(glowTexture());
    const colours = WHEEL_TOOLS.map((tool) => new THREE.Color(tool.hex).convertLinearToSRGB());
    const anchors = WHEEL_TOOLS.map((_, i) => {
      const a = (i / WHEEL_TOOLS.length) * TAU;
      return new THREE.Vector3(Math.cos(a) * RIM, Math.sin(a) * RIM, 0);
    });
    anchors.forEach((anchor, i) => {
      const material = keep(
        new THREE.SpriteMaterial({ ...additive, map: glow, color: new THREE.Color(WHEEL_TOOLS[i].hex) }),
      );
      const node = new THREE.Sprite(material);
      node.position.copy(anchor);
      node.scale.setScalar(1.5);
      rim.add(node);
    });

    // The hub: a bright core with the prompt mark facing the viewer.
    const core = new THREE.Sprite(
      keep(new THREE.SpriteMaterial({ ...additive, map: glow, color: new THREE.Color("#1fb9d6"), opacity: 0.8 })),
    );
    core.scale.setScalar(3.6);
    const mark = new THREE.Sprite(
      keep(new THREE.SpriteMaterial({ ...additive, map: keep(promptTexture()) })),
    );
    mark.scale.setScalar(1.7);
    mark.position.z = 0.25;
    wheel.add(core, mark);

    ARCS.forEach(([from, to], i) => {
      const a = anchors[from];
      const b = anchors[to];
      const mid = a.clone().add(b).multiplyScalar(0.28);
      mid.z = 1.1 + a.distanceTo(b) * 0.2;
      const tube = keep(
        new THREE.TubeGeometry(new THREE.QuadraticBezierCurve3(a, mid, b), 72, 0.018, 5, false),
      );
      const material = keep(
        new THREE.ShaderMaterial({
          ...additive,
          uniforms: {
            uTime: uniforms.uTime,
            uEnergy: uniforms.uEnergy,
            uPhase: { value: i * 0.37 },
            uFrom: { value: colours[from] },
            uTo: { value: colours[to] },
          },
          vertexShader: ARC_VERTEX,
          fragmentShader: ARC_FRAGMENT,
        }),
      );
      rim.add(new THREE.Mesh(tube, material));
    });

    const small = root.clientWidth < 640;
    const sparkCount = small ? 260 : 620;
    const seeds = new Float32Array(sparkCount * 4);
    for (let i = 0; i < seeds.length; i++) seeds[i] = Math.random();
    const sparkGeometry = keep(new THREE.BufferGeometry());
    sparkGeometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(sparkCount * 3), 3));
    sparkGeometry.setAttribute("aSeed", new THREE.BufferAttribute(seeds, 4));
    const sparkSize = { value: 60 };
    const sparks = new THREE.Points(
      sparkGeometry,
      keep(
        new THREE.ShaderMaterial({
          ...additive,
          uniforms: {
            ...uniforms,
            uSize: sparkSize,
            uPalette: {
              value: ["#19dfe8", "#4d7dff", "#a05cff", "#ff57bd", "#ffb04a"].map((hex) =>
                new THREE.Color(hex).convertLinearToSRGB(),
              ),
            },
          },
          vertexShader: SPARK_VERTEX,
          fragmentShader: SPARK_FRAGMENT,
        }),
      ),
    );
    sparks.frustumCulled = false;
    wheel.add(sparks);

    // --- Layout ---------------------------------------------------------------
    const pose = { x: 0, y: 0, tilt: 0, roll: 0, distance: 0 };
    let blocked = { left: 0, right: 0, top: 0, bottom: 0 };
    let width = 1;
    let height = 1;
    const layout = () => {
      width = Math.max(root.clientWidth, 1);
      height = Math.max(root.clientHeight, 1);
      renderer.setSize(width, height, false);
      camera.aspect = width / height;
      // World units across the view at the wheel's distance.
      const wide = width >= 1024;
      const phone = width < 640;
      const wheelPixels = wide
        ? Math.min(width * 0.74, height * 1.32)
        : phone
          ? Math.max(width * 1.32, 470)
          : Math.min(width * 1.32, height * 0.8);
      // On narrow screens the wheel sits above the headline.
      const centerY = phone ? Math.min(height * 0.25, 215) : height * 0.3;
      pose.distance = (RIM * 2 * height) / (wheelPixels * 2 * Math.tan((camera.fov * Math.PI) / 360));
      const unitsPerPixel = (RIM * 2) / wheelPixels;
      pose.x = wide ? width * 0.2 * unitsPerPixel : width * 0.04 * unitsPerPixel;
      pose.y = wide ? height * 0.005 * unitsPerPixel : (height / 2 - centerY) * unitsPerPixel;
      pose.tilt = wide ? -0.98 : -0.95;
      pose.roll = -0.3;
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
    const pointer = { x: 0, y: 0 };
    let speed = still ? IDLE : LAUNCH_SPEED;
    let yaw = 0;
    let pitch = 0;
    let readoutAt = 0;

    const place = () => {
      wheel.position.set(pose.x, pose.y, 0);
      wheel.rotation.set(pose.tilt + pitch, yaw, 0);
      wheel.rotateOnWorldAxis(new THREE.Vector3(0, 0, 1), pose.roll);
      camera.position.set(0, 0, pose.distance);
      rim.rotation.z = uniforms.uSpin.value;
      scene.updateMatrixWorld();
    };

    const drawLabels = () => {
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
        label.style.opacity = (clear * (0.72 + near * 0.28)).toFixed(3);
      });
    };

    const frame = (dt: number, now: number) => {
      speed = IDLE + (speed - IDLE) * Math.exp(-FRICTION * dt);
      uniforms.uTime.value += dt;
      uniforms.uSpin.value += speed * dt;
      const energy = THREE.MathUtils.clamp((Math.abs(speed) - IDLE) / 4.5, 0, 1);
      uniforms.uEnergy.value += (energy - uniforms.uEnergy.value) * Math.min(dt * 5, 1);
      const ease = 1 - Math.exp(-3.2 * dt);
      yaw += (pointer.x * 0.16 - yaw) * ease;
      pitch += (pointer.y * 0.1 - pitch) * ease;
      place();
      drawLabels();
      renderer.render(scene, camera);
      if (now - readoutAt > 120 && readout.current) {
        readoutAt = now;
        readout.current.textContent = ((Math.abs(speed) / TAU) * 60).toFixed(1);
      }
    };

    let raf = 0;
    let last = 0;
    let slowFrames = 0;
    let frames = 0;
    const loop = (now: number) => {
      raf = requestAnimationFrame(loop);
      const elapsed = last ? (now - last) / 1000 : 1 / 60;
      last = now;
      frame(Math.min(elapsed, 0.05), now);
      if (frames < 120) {
        frames += 1;
        if (elapsed > 1 / 38) slowFrames += 1;
        if (frames === 120 && slowFrames > 60 && pixelRatio > 1) {
          pixelRatio = 1;
          renderer.setPixelRatio(1);
          layout();
        }
      }
    };
    let onScreen = true;
    const sync = () => {
      const run = !still && onScreen && document.visibilityState === "visible";
      if (run && !raf) {
        last = 0;
        raf = requestAnimationFrame(loop);
      } else if (!run && raf) {
        cancelAnimationFrame(raf);
        raf = 0;
      }
    };
    const drawStill = () => {
      place();
      drawLabels();
      renderer.render(scene, camera);
    };

    layout();
    drawStill();
    onReady();

    // --- Input ----------------------------------------------------------------
    let dragging = false;
    let dragX = 0;
    let dragAt = 0;
    root.addEventListener(
      "pointerdown",
      (event) => {
        dragging = true;
        dragX = event.clientX;
        dragAt = event.timeStamp;
        root.dataset.grabbing = "";
      },
      { signal },
    );
    window.addEventListener(
      "pointermove",
      (event) => {
        const box = root.getBoundingClientRect();
        pointer.x = THREE.MathUtils.clamp(((event.clientX - box.left) / box.width) * 2 - 1, -1, 1);
        pointer.y = THREE.MathUtils.clamp(((event.clientY - box.top) / box.height) * 2 - 1, -1, 1);
        if (!dragging) return;
        const dt = Math.max(event.timeStamp - dragAt, 8) / 1000;
        const target = ((event.clientX - dragX) / width) * 7 / dt;
        speed = THREE.MathUtils.clamp(speed + (target - speed) * 0.3, -MAX_SPEED, MAX_SPEED);
        dragX = event.clientX;
        dragAt = event.timeStamp;
      },
      { signal, passive: true },
    );
    const release = () => {
      dragging = false;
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
        speed = Math.min(speed + Math.min(delta, 120) * 0.006, MAX_SPEED);
      },
      { signal, passive: true },
    );

    document.addEventListener("visibilitychange", sync, { signal });
    const seen = new IntersectionObserver(([entry]) => {
      onScreen = entry.isIntersecting;
      sync();
    });
    seen.observe(root);
    const resized = new ResizeObserver(() => {
      layout();
      if (!raf) drawStill();
    });
    resized.observe(root);
    if (avoid.current) resized.observe(avoid.current);

    renderer.domElement.addEventListener(
      "webglcontextlost",
      (event) => {
        event.preventDefault();
        onScreen = false;
        sync();
      },
      { signal },
    );
    renderer.domElement.addEventListener(
      "webglcontextrestored",
      () => {
        onScreen = true;
        layout();
        drawStill();
        sync();
      },
      { signal },
    );

    return () => {
      controller.abort();
      cancelAnimationFrame(raf);
      seen.disconnect();
      resized.disconnect();
      for (const item of disposables) item.dispose();
      renderer.dispose();
      renderer.domElement.remove();
    };
  }, [avoid, onReady, readout]);

  return (
    <div ref={rootRef} className={cn("cursor-grab touch-pan-y data-[grabbing]:cursor-grabbing", className)}>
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
