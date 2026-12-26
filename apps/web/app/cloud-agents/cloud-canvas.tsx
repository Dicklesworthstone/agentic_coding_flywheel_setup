"use client";

import { type RefObject, useEffect, useRef } from "react";
import * as THREE from "three";
import { arcTint, buildWheel, LAMP_SIZE, RIM, SPECTRUM_GLSL } from "@/components/home/wheel-scene";
import { labelMover, openStage, type WheelState } from "@/components/home/wheel-stage";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn } from "@/lib/utils";
import { BASE, PUFFS, ROLL, TILT } from "./cloud-shape";

/**
 * The home page's flywheel, running inside a cloud. The wheel is drawn as it is
 * at home. The cloud is a volume marched a ray at a time, lit only by the wheel
 * in the middle of it: the rim, the hub and ten lamps, one for each tool. It is
 * drawn small, since fog has no edges to lose, and laid over the wheel.
 */

const TAU = Math.PI * 2;
/** Idle speed in radians per second. */
const IDLE = 0.13;
const FRICTION = 0.7;
/** Seconds between one tool arriving and the next. */
const STAGGER = 0.22;

type Three = readonly [number, number, number];
const vec3 = (at: Three) => `vec3(${at.map((n) => n.toFixed(3)).join(", ")})`;

/** The box the cloud is in. Only this much of the picture is drawn, and only this much of a ray is walked. */
const BOX: { from: Three; to: Three } = { from: [-6.4, -2, -3.4], to: [6.4, 4.8, 3.9] };

/** The heaps never move, so how far everything is from them is worked out once and kept: this many cells, in this much room. */
const CELLS: Three = [140, 80, 85];
const ROOM: { from: Three; size: Three } = { from: [-7, -2.6, -4], size: [14, 8, 8.5] };

/** Distance to the heaps, run together. */
const HEAPS_GLSL = /* glsl */ `
  float heaps(vec3 p) {
    float d = 1e3;
    float one;
    float h;
    ${PUFFS.map(
      ([x, y, z, size]) => `
    one = distance(p, ${vec3([x, y, z])}) - ${size.toFixed(3)};
    h = max(0.8 - abs(d - one), 0.0) / 0.8;
    d = min(d, one) - h * h * 0.2;`,
    ).join("")}
    return d;
  }
`;

const FILL_VERTEX = /* glsl */ `
  void main() {
    gl_Position = vec4(position.xy, 0.0, 1.0);
  }
`;

const HEAPS_FRAGMENT = /* glsl */ `
  precision highp float;
  uniform float uSlice;
  ${HEAPS_GLSL}
  void main() {
    vec3 cell = ${vec3(ROOM.size)} / ${vec3(CELLS)};
    vec3 p = ${vec3(ROOM.from)} + vec3(gl_FragCoord.xy, uSlice + 0.5) * cell;
    // Straight lines between cells cut the corners of a curve. This takes the average of that error out.
    float d = heaps(p);
    float curve = heaps(p + vec3(cell.x, 0.0, 0.0)) + heaps(p - vec3(cell.x, 0.0, 0.0));
    curve += heaps(p + vec3(0.0, cell.y, 0.0)) + heaps(p - vec3(0.0, cell.y, 0.0));
    curve += heaps(p + vec3(0.0, 0.0, cell.z)) + heaps(p - vec3(0.0, 0.0, cell.z));
    gl_FragColor = vec4(d - (curve - 6.0 * d) / 12.0);
  }
`;

const CLOUD_VERTEX = /* glsl */ `
  uniform mat4 uFromScreen;
  uniform vec4 uBounds;
  varying vec4 vFar;
  void main() {
    vec2 at = mix(uBounds.xy, uBounds.zw, position.xy * 0.5 + 0.5);
    vFar = uFromScreen * vec4(at, 1.0, 1.0);
    gl_Position = vec4(at, 0.0, 1.0);
  }
`;

const CLOUD_FRAGMENT = /* glsl */ `
  precision highp float;
  precision highp sampler3D;
  varying vec4 vFar;
  uniform sampler3D uNoise;
  uniform sampler3D uHeaps;
  uniform vec3 uEye;
  uniform mat3 uToWheel;
  uniform vec3 uLampAt[10];
  uniform vec3 uLampLight[10];
  uniform vec3 uHues[5];
  uniform float uSpin;
  uniform float uTime;
  uniform float uFormed;

  const float STEP = 0.21;

  ${SPECTRUM_GLSL}

  float noise(vec3 p) {
    vec3 i = floor(p);
    vec3 f = fract(p);
    return texture(uNoise, (i + f * f * (3.0 - 2.0 * f) + 0.5) / 32.0).r;
  }

  ${HEAPS_GLSL}

  /** Distance to the cloud: the heaps, cut off flat underneath. */
  float edge(vec3 p) {
    return max(texture(uHeaps, (p - ${vec3(ROOM.from)}) / ${vec3(ROOM.size)}).r, ${BASE.toFixed(2)} - p.y);
  }

  /** Rounded lumps, with creases between them. */
  float lump(float n) {
    return 1.0 - abs(n * 2.0 - 1.0);
  }

  /** Each noise is looked up only where it could still make a difference. The lumps come to 0.82 at most, and the fine ones to 0.2. */
  float thickness(vec3 p, float d, bool fine) {
    float base = (uFormed - 1.0) * 2.5 - d * 1.15 - 1.55;
    if (base + (fine ? 1.02 : 0.92) * 2.5 <= 0.0) return 0.0;
    vec3 q = p + vec3(uTime * 0.05, uTime * -0.02, uTime * 0.03);
    float n = lump(noise(q * 0.85)) * 0.55 + lump(noise(q * 1.9 + 7.3)) * 0.27;
    if (!fine) n += 0.1;
    else if (base + (n + 0.2) * 2.5 > 0.0 && base + n * 2.5 < 1.0) n += noise(q * 4.3 + 3.1) * 0.13 + noise(q * 9.1 + 1.7) * 0.07;
    return clamp(base + n * 2.5, 0.0, 1.0);
  }

  /** The wheel's light at a point in the cloud. */
  vec3 glow(vec3 q) {
    float r = length(q.xy);
    float a = atan(q.y, q.x);
    vec3 tint = spectrum(a / ${TAU.toFixed(6)} + 0.42 + r / ${RIM.toFixed(1)} * 0.1);
    float offRim = length(vec2(r - ${RIM.toFixed(1)}, q.z));
    float offDisc = length(vec2(max(r - ${RIM.toFixed(1)}, 0.0), q.z));
    vec3 light = tint * (0.55 * exp(-offRim * 1.5) + 0.62 * exp(-offDisc * 0.8));
    light += vec3(0.25, 0.62, 1.0) * 1.4 * exp(-length(q) * 0.85);
    // Only the lamps on either side of this point are near enough to matter.
    float slot = floor((a - uSpin) / ${(TAU / 10).toFixed(6)} + 0.5);
    for (float k = -1.0; k < 1.5; k += 1.0) {
      int lamp = int(mod(slot + k, 10.0));
      vec3 away = q - uLampAt[lamp];
      light += uLampLight[lamp] / (0.35 + dot(away, away) * 1.4);
    }
    return light;
  }

  void main() {
    vec3 way = normalize(vFar.xyz / vFar.w - uEye);

    // Only the box the cloud is in is worth walking through.
    vec3 a = (${vec3(BOX.from)} - uEye) / way;
    vec3 b = (${vec3(BOX.to)} - uEye) / way;
    vec3 lo = min(a, b);
    vec3 hi = max(a, b);
    float t = max(max(lo.x, lo.y), lo.z);
    float end = min(min(hi.x, hi.y), hi.z);
    if (t > end) discard;

    // Where this ray goes through the wheel: fog past that point is behind it.
    vec3 fromEye = uToWheel * uEye;
    vec3 wheelWay = uToWheel * way;
    float wheelAt = -fromEye.z / wheelWay.z;
    if (wheelAt < 0.0) wheelAt = 1e3;
    // Straight out from the wheel's face.
    vec3 axis = vec3(uToWheel[0].z, uToWheel[1].z, uToWheel[2].z);

    // A different start for each pixel turns banding into grain.
    t += STEP * fract(52.9829189 * fract(dot(gl_FragCoord.xy, vec2(0.06711056, 0.00583715))));

    vec3 light = vec3(0.0);
    float through = 1.0;
    float inFront = 1.0;
    for (int i = 0; i < 56; i++) {
      if (t > end || through < 0.02) break;
      vec3 p = uEye + way * t;
      float d = edge(p);
      // Out here the distance decides where the ray stops next, so it has to be exact.
      if (d > 0.98) d = max(heaps(p), ${BASE.toFixed(2)} - p.y);
      if (d > 1.0) {
        t += max(d - 0.8, STEP);
        continue;
      }
      float thick = thickness(p, d, true);
      if (thick > 0.01) {
        vec3 q = uToWheel * p;
        // What stands between here and the disc.
        vec3 nearer = p - axis * sign(q.z) * 0.55;
        float veil = thickness(nearer, edge(nearer), false);
        vec3 lit = glow(q) * exp(-veil * 1.3) * 1.9;
        // The night sky, up and to the left. What stands in its way gives the heaps their shape.
        vec3 above = p + vec3(-0.34, 0.5, 0.3);
        float shade = thickness(above, edge(above), false);
        // The higher up, the more the wheel's own colours give way to the sky's: all of them mixed is brown.
        lit = mix(lit, dot(lit, vec3(0.3, 0.4, 0.3)) * vec3(0.42, 0.62, 1.35), smoothstep(-0.4, 2.0, p.y) * 0.85);
        lit += mix(vec3(0.13, 0.10, 0.60), vec3(0.20, 0.42, 1.0), smoothstep(-1.0, 3.6, p.y)) * exp(-shade * 2.8) * 0.72;
        float taken = 1.0 - exp(-thick * STEP * 2.9);
        light += through * taken * lit;
        through *= 1.0 - taken;
        if (t < wheelAt) inFront = through;
      }
      t += STEP;
    }
    light = 1.0 - exp(-light * 1.5);
    gl_FragColor = vec4(light, 1.0 - inFront);
  }
`;

const LAY_VERTEX = /* glsl */ `
  uniform vec4 uBounds;
  varying vec2 vAt;
  void main() {
    vec2 at = mix(uBounds.xy, uBounds.zw, position.xy * 0.5 + 0.5);
    vAt = at * 0.5 + 0.5;
    gl_Position = vec4(at, 0.0, 1.0);
  }
`;

// Four taps, half a texel out, so the grain in the small picture doesn't show.
const LAY_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec2 vAt;
  uniform sampler2D uCloud;
  uniform vec2 uTexel;
  void main() {
    vec4 sum = texture2D(uCloud, vAt + uTexel * vec2(0.5, 1.0)) + texture2D(uCloud, vAt + uTexel * vec2(-1.0, 0.5));
    sum += texture2D(uCloud, vAt + uTexel * vec2(-0.5, -1.0)) + texture2D(uCloud, vAt + uTexel * vec2(1.0, -0.5));
    gl_FragColor = sum * 0.25;
  }
`;

/** 32 cubed random values. The shader smooths between them. */
function noiseTexture(): THREE.Data3DTexture {
  const texture = new THREE.Data3DTexture(crypto.getRandomValues(new Uint8Array(32 ** 3)), 32, 32, 32);
  texture.format = THREE.RedFormat;
  texture.minFilter = THREE.LinearFilter;
  texture.magFilter = THREE.LinearFilter;
  texture.wrapS = THREE.RepeatWrapping;
  texture.wrapT = THREE.RepeatWrapping;
  texture.wrapR = THREE.RepeatWrapping;
  texture.unpackAlignment = 1;
  texture.needsUpdate = true;
  return texture;
}

const between = THREE.MathUtils.smoothstep;

export interface CloudTool {
  name: string;
  hex: string;
}

interface CloudCanvasProps {
  className?: string;
  /** Ten of them, in order round the rim. */
  tools: readonly CloudTool[];
  /** Text the cloud is behind; labels fade out while they cross it. */
  avoid: RefObject<HTMLElement | null>;
  onState: (state: WheelState) => void;
}

export default function CloudCanvas({ className, tools, avoid, onState }: CloudCanvasProps) {
  const rootRef = useRef<HTMLDivElement>(null);
  const labelsRef = useRef<HTMLDivElement>(null);
  const reducedMotion = useReducedMotion();

  useEffect(() => {
    const root = rootRef.current;
    const labelLayer = labelsRef.current;
    if (!root || !labelLayer) return;

    return openStage(root, { fov: 34, gpuOnly: true, reducedMotion, onState }, (stage) => {
      const { scene, camera, renderer, signal } = stage;
      const { wheel, rim, anchors, setLamp, uniforms, sparkSize, dispose } = buildWheel({
        lamps: tools.map((tool) => tool.hex),
        sparks: root.clientWidth < 640 ? 160 : 380,
      });
      // The wheel and the cloud lean together as the pointer moves.
      const sky = new THREE.Group();
      sky.add(wheel);
      scene.add(sky);
      // `draw` does it, because the rays and the labels need everything's place first.
      scene.matrixWorldAutoUpdate = false;
      wheel.rotation.set(TILT, 0, 0);
      wheel.rotateOnWorldAxis(new THREE.Vector3(0, 0, 1), ROLL);

      // --- Cloud --------------------------------------------------------------
      const small = new THREE.WebGLRenderTarget(1, 1, { type: THREE.HalfFloatType, depthBuffer: false });
      const cover = new THREE.PlaneGeometry(2, 2);
      const noise = noiseTexture();
      const heaps = new THREE.WebGL3DRenderTarget(...CELLS, {
        type: THREE.HalfFloatType,
        format: THREE.RedFormat,
        magFilter: THREE.LinearFilter,
        depthBuffer: false,
      });
      const tints = tools.map((tool) => arcTint(tool.hex));
      /** The part of the picture the cloud is in, from its bottom left to its top right. */
      const bounds = { value: new THREE.Vector4(-1, -1, 1, 1) };
      const cloudUniforms = {
        uNoise: { value: noise },
        uHeaps: { value: heaps.texture },
        uEye: { value: new THREE.Vector3() },
        uFromScreen: { value: new THREE.Matrix4() },
        uToWheel: { value: new THREE.Matrix3() },
        uBounds: bounds,
        uLampAt: { value: new Float32Array(30) },
        uLampLight: { value: new Float32Array(30) },
        uHues: uniforms.uHues,
        uSpin: uniforms.uSpin,
        uTime: uniforms.uTime,
        uFormed: { value: 1 },
      };
      const cloud = new THREE.Mesh(
        cover,
        new THREE.ShaderMaterial({
          uniforms: cloudUniforms,
          vertexShader: CLOUD_VERTEX,
          fragmentShader: CLOUD_FRAGMENT,
          blending: THREE.NoBlending,
          depthTest: false,
          depthWrite: false,
        }),
      );
      const cloudScene = new THREE.Scene();
      cloudScene.add(cloud);
      const lay = new THREE.Mesh(
        cover,
        new THREE.ShaderMaterial({
          uniforms: { uCloud: { value: small.texture }, uTexel: { value: new THREE.Vector2() }, uBounds: bounds },
          vertexShader: LAY_VERTEX,
          fragmentShader: LAY_FRAGMENT,
          transparent: true,
          premultipliedAlpha: true,
          depthTest: false,
          depthWrite: false,
        }),
      );
      lay.renderOrder = 1;
      scene.add(lay);
      for (const quad of [cloud, lay]) quad.frustumCulled = false;

      const slice = { value: 0 };
      const filler = new THREE.Mesh(
        cover,
        new THREE.ShaderMaterial({
          uniforms: { uSlice: slice },
          vertexShader: FILL_VERTEX,
          fragmentShader: HEAPS_FRAGMENT,
          blending: THREE.NoBlending,
          depthTest: false,
          depthWrite: false,
        }),
      );
      filler.frustumCulled = false;
      /** Fills in how far everything is from the heaps, a slice at a time. A lost context takes it away. */
      const fillHeaps = () => {
        for (slice.value = 0; slice.value < CELLS[2]; slice.value++) {
          renderer.setRenderTarget(heaps, slice.value);
          renderer.render(filler, camera);
        }
        renderer.setRenderTarget(null);
      };
      renderer.domElement.addEventListener("webglcontextrestored", fillHeaps, { signal });

      // --- Layout -------------------------------------------------------------
      let blocked = { left: 0, right: 0, top: 0, bottom: 0 };
      const layout = () => {
        const { width, height } = stage;
        // Beside the text where there's room, and above it where there isn't.
        // The breakpoints match home.module.css.
        const wide = width >= 1024;
        const short = !wide && width >= 640 && window.innerHeight <= 540;
        // Across the rim, in pixels; the cloud is about a quarter wider, and half as tall.
        const size = wide ? Math.min(width * 0.47, height * 0.9) : short ? width * 0.4 : Math.min(Math.max(width * 0.86, 280), height * 0.58);
        const place = { size, x: wide ? 0.72 : short ? 0.76 : 0.5, y: wide || short ? 0.53 : (96 + size * 0.4) / height };
        const unit = (RIM * 2) / place.size;
        camera.position.z = (unit * height) / (2 * Math.tan((camera.fov * Math.PI) / 360));
        sky.position.set((place.x - 0.5) * width * unit, (0.5 - place.y) * height * unit, 0);
        sparkSize.value = 30 * stage.pixelRatio * (height / 800) * (wide ? 1 : 0.75);

        // Half the size once the stage has given up on a sharp picture.
        const shrink = (stage.pixelRatio > 1 ? 0.7 : 0.55) * Math.min(1, 1300 / width);
        small.setSize(Math.max(Math.round(width * shrink), 1), Math.max(Math.round(height * shrink), 1));
        lay.material.uniforms.uTexel.value.set(1 / small.width, 1 / small.height);

        const box = root.getBoundingClientRect();
        const text = avoid.current?.getBoundingClientRect();
        blocked = text
          ? { left: text.left - box.left - 20, right: text.right - box.left + 20, top: text.top - box.top - 40, bottom: text.bottom - box.top + 20 }
          : { left: 0, right: 0, top: 0, bottom: 0 };
      };

      // --- Frame --------------------------------------------------------------
      const moveLabel = (Array.from(labelLayer.children) as HTMLElement[]).map((label) => labelMover(label, " translate(-50%, 16px)"));
      const point = new THREE.Vector3();
      const toScreen = new THREE.Matrix4();
      const pointer = { x: 0, y: 0 };
      /** Seconds since each tool last went to work. */
      const since = tools.map(() => Number.POSITIVE_INFINITY);
      const flare = (i: number) => (since[i] < 6 ? between(since[i], 0, 0.22) * Math.exp(-1.7 * since[i]) : 0);
      let speed = IDLE + 1.3;
      /** Seconds since the cloud began to form. */
      let running = stage.canSpin ? 0 : Number.POSITIVE_INFINITY;
      let nextFlare = 4;
      if (stage.canSpin) cloudUniforms.uFormed.value = 0;

      const draw = () => {
        rim.rotation.z = uniforms.uSpin.value;
        uniforms.uIgnition.value = between(running, 0.6, 2.8);
        scene.updateMatrixWorld();
        camera.updateMatrixWorld();

        // Everything the rays need, in the cloud's own space.
        toScreen.multiplyMatrices(camera.projectionMatrix, camera.matrixWorldInverse).multiply(sky.matrixWorld);
        cloudUniforms.uFromScreen.value.copy(toScreen).invert();
        cloudUniforms.uEye.value.copy(camera.position);
        sky.worldToLocal(cloudUniforms.uEye.value);
        cloudUniforms.uToWheel.value.setFromMatrix4(wheel.matrix).transpose();

        // Its box on the screen, and room for the four taps around each pixel.
        const [sideways, upwards] = [4 / small.width, 4 / small.height];
        const edges = bounds.value.set(1, 1, -1, -1);
        for (let corner = 0; corner < 8; corner++) {
          const from = (axis: 0 | 1 | 2) => (corner & (1 << axis) ? BOX.to : BOX.from)[axis];
          point.set(from(0), from(1), from(2)).applyMatrix4(toScreen);
          edges.x = Math.max(Math.min(edges.x, point.x - sideways), -1);
          edges.y = Math.max(Math.min(edges.y, point.y - upwards), -1);
          edges.z = Math.min(Math.max(edges.z, point.x + sideways), 1);
          edges.w = Math.min(Math.max(edges.w, point.y + upwards), 1);
        }

        anchors.forEach((anchor, i) => {
          const on = between(running, 0.7 + i * STAGGER, 1.2 + i * STAGGER);
          const flash = flare(i);
          const lit = on * (1 + flash * 3.6);
          setLamp(i, Math.max(LAMP_SIZE * on * (0.9 + flash * 0.6), 0.001));
          const angle = (i / 10) * TAU + uniforms.uSpin.value;
          point.set(Math.cos(angle), Math.sin(angle), 0).multiplyScalar(RIM).toArray(cloudUniforms.uLampAt.value, i * 3);
          point.setFromColor(tints[i]).multiplyScalar(lit * 1.5).toArray(cloudUniforms.uLampLight.value, i * 3);

          point.copy(anchor).applyMatrix4(rim.matrixWorld);
          // Only the near side of the wheel is out of the cloud.
          const near = between(point.z, 1.6, 3.4);
          point.project(camera);
          const x = ((point.x + 1) / 2) * stage.width;
          const y = ((1 - point.y) / 2) * stage.height;
          const inside = Math.min(x - blocked.left, blocked.right - x, y - blocked.top, blocked.bottom - y);
          const clear = 1 - between(inside, -40, 20);
          moveLabel[i](x, y, near * clear * Math.min(lit, 1));
        });

        renderer.setRenderTarget(small);
        renderer.render(cloudScene, camera);
        renderer.setRenderTarget(null);
        renderer.render(scene, camera);
      };

      window.addEventListener(
        "pointermove",
        (event) => {
          if (event.pointerType !== "mouse") return;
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
          if (stage.running) speed = Math.min(speed + Math.min(delta, 120) * 0.004, 5);
        },
        { signal, passive: true },
      );
      // The text can change size without the hero doing so, as when the fonts arrive.
      const resized = new ResizeObserver(() => stage.refresh());
      if (avoid.current) resized.observe(avoid.current);

      return {
        // A program is made for what it's drawn into, so each has to be compiled with its own target set.
        prepare: async () => {
          const compileFor = (target: THREE.WebGLRenderTarget, part: THREE.Object3D) => {
            renderer.setRenderTarget(target);
            return renderer.compileAsync(part, camera);
          };
          const compiled = [compileFor(heaps, filler), compileFor(small, cloudScene)];
          renderer.setRenderTarget(null);
          await Promise.all(compiled);
          if (!signal.aborted) fillHeaps();
        },
        layout,
        draw,
        step: (dt) => {
          running += dt;
          uniforms.uTime.value += dt;
          speed = IDLE + (speed - IDLE) * Math.exp(-FRICTION * dt);
          uniforms.uSpin.value += speed * dt;
          const energy = THREE.MathUtils.clamp((speed - IDLE) / 4, 0, 1);
          uniforms.uEnergy.value += (energy - uniforms.uEnergy.value) * Math.min(dt * 5, 1);
          cloudUniforms.uFormed.value = between(running, 0, 2.4);

          // Now and then a tool goes to work, and lights up its side of the cloud.
          if (running > nextFlare) {
            nextFlare = running + 0.9 + Math.random() * 1.4;
            since[Math.floor(Math.random() * since.length)] = 0;
          }
          since.forEach((seconds, i) => {
            since[i] = seconds + dt;
          });

          const ease = 1 - Math.exp(-2.6 * dt);
          sky.rotation.y += (pointer.x * 0.16 - sky.rotation.y) * ease;
          sky.rotation.x += (pointer.y * 0.09 - sky.rotation.x) * ease;
          draw();
        },
        resume: (away) => {
          speed = IDLE + (speed - IDLE) * Math.exp(-FRICTION * away);
        },
        settle: () => {
          running = Number.POSITIVE_INFINITY;
          cloudUniforms.uFormed.value = 1;
          since.fill(Number.POSITIVE_INFINITY);
        },
        dispose: () => {
          resized.disconnect();
          cover.dispose();
          noise.dispose();
          heaps.dispose();
          small.dispose();
          filler.material.dispose();
          cloud.material.dispose();
          lay.material.dispose();
          dispose();
        },
      };
    });
  }, [avoid, onState, reducedMotion, tools]);

  return (
    <div ref={rootRef} className={cn("pointer-events-none", className)}>
      <div ref={labelsRef} aria-hidden="true" className="absolute inset-0 select-none overflow-hidden">
        {tools.map((tool) => (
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
