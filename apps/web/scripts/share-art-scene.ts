import * as THREE from "three";
import { buildWheel, SPECTRUM, type WheelHues } from "../components/home/wheel-scene";
import { WHEEL_TOOLS } from "../components/home/wheel-tools";
import {
  ART_HEIGHT,
  ART_WIDTH,
  SHARE_DISTANCE,
  SHARE_HUES,
  SHARE_POSE,
  SHARE_SPIN,
  SHARE_UNIT,
  type ShareTheme,
} from "../lib/share-wheel";

/**
 * The browser half of scripts/render-share-art.mjs. Renders the landing page's
 * flywheel as a long exposure: many sub-frames of a fast spin added together in
 * floating point, then bloom, a film-like curve, and the card's own backdrop.
 */

const SCALE = 2;
const EXPOSURES = 48;
/** How far the wheel turns while the shutter is open, in radians and seconds. */
const SWEEP = 0.05;
const SHUTTER = 0.22;

const QUAD_VERTEX = /* glsl */ `
  varying vec2 vUv;
  void main() { vUv = uv; gl_Position = vec4(position.xy, 0.0, 1.0); }
`;

const BLUR_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec2 vUv;
  uniform sampler2D uImage;
  uniform vec2 uStep;
  uniform float uKnee;
  void main() {
    vec3 sum = vec3(0.0);
    float total = 0.0;
    for (int i = -12; i <= 12; i++) {
      float w = exp(-float(i * i) / 50.0);
      vec3 c = texture2D(uImage, vUv + uStep * float(i)).rgb;
      sum += w * max(c - uKnee, 0.0);
      total += w;
    }
    gl_FragColor = vec4(sum / total, 1.0);
  }
`;

const FINISH_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec2 vUv;
  uniform sampler2D uImage;
  uniform sampler2D uNear;
  uniform sampler2D uMid;
  uniform sampler2D uFar;
  uniform vec3 uAirA;
  uniform vec3 uAirB;
  uniform vec3 uAirC;
  uniform vec3 uInk;
  uniform vec2 uHub;

  // A soft pool of light, round on the card whatever its aspect.
  float pool(vec2 at, float reach) {
    vec2 d = (vUv - at) * vec2(${(ART_WIDTH / ART_HEIGHT).toFixed(4)}, 1.0) / reach;
    return exp(-dot(d, d) * 2.6);
  }

  void main() {
    vec3 light = texture2D(uImage, vUv).rgb;
    vec3 glow = texture2D(uNear, vUv).rgb * 0.30 + texture2D(uMid, vUv).rgb * 0.16 + texture2D(uFar, vUv).rgb * 0.20;
    // Deep shadows and clean highlights: the disc's own shader has already
    // rolled its brightest parts off once.
    vec3 col = pow(clamp(light * 1.28, 0.0, 1.0), vec3(1.5)) + glow;
    float luma = dot(col, vec3(0.2126, 0.7152, 0.0722));
    col = max(mix(vec3(luma), col, 1.32), 0.0);
    col = col / (1.0 + max(max(col.r, max(col.g, col.b)) - 0.9, 0.0));
    // The copy sits on the left, so the wheel falls into shadow there.
    col *= mix(0.07, 1.0, smoothstep(0.32, 0.72, vUv.x));

    vec3 air = uInk;
    air += uAirA * 0.09 * pool(vec2(0.05, 1.10), 0.95);
    air += uAirB * 0.20 * pool(uHub + vec2(0.06, 0.08), 0.95);
    air += uAirC * 0.10 * pool(vec2(0.62, -0.15), 0.72);
    col = air + col * (1.0 - air);
    gl_FragColor = vec4(col, 1.0);
  }
`;

/** A small seeded generator, so the same art comes out of every run. */
function seeded(seed: number): () => number {
  let state = seed;
  return () => {
    state = (state + 0x6d2b79f5) | 0;
    let t = Math.imul(state ^ (state >>> 15), 1 | state);
    t = (t + Math.imul(t ^ (t >>> 7), 61 | t)) ^ t;
    return ((t ^ (t >>> 14)) >>> 0) / 4294967296;
  };
}

const rgb = (hex: string): [number, number, number] => {
  const value = Number.parseInt(hex.slice(1), 16);
  return [((value >> 16) & 255) / 255, ((value >> 8) & 255) / 255, (value & 255) / 255];
};

function renderShareArt(theme: ShareTheme): string {
  const width = ART_WIDTH * SCALE;
  const height = ART_HEIGHT * SCALE;
  const renderer = new THREE.WebGLRenderer({ antialias: false, preserveDrawingBuffer: true });
  renderer.setSize(width, height, false);
  renderer.autoClear = false;

  const hex = SHARE_HUES[theme];
  const hues = theme === "default" ? SPECTRUM : (hex.map(rgb) as unknown as WheelHues);
  const scene = new THREE.Scene();
  const { wheel, rim, core, lampSprites, sparkCloud, uniforms, sparkSize } = buildWheel({
    // Only the home card has the ten tools on it; the others draw their own lamps.
    lamps: theme === "default" ? WHEEL_TOOLS.map((tool) => tool.hex) : [],
    hues,
    sparks: 1500,
    mark: false,
    random: seeded(20),
  });
  scene.add(wheel);
  const camera = new THREE.PerspectiveCamera(SHARE_POSE.fov, width / height, 0.1, 100);
  camera.position.z = SHARE_DISTANCE;
  wheel.position.set((SHARE_POSE.x - ART_WIDTH / 2) * SHARE_UNIT, (ART_HEIGHT / 2 - SHARE_POSE.y) * SHARE_UNIT, 0);
  wheel.rotation.set(SHARE_POSE.tilt, 0, 0);
  wheel.rotateOnWorldAxis(new THREE.Vector3(0, 0, 1), SHARE_POSE.roll);
  sparkSize.value = 40 * SCALE;
  uniforms.uEnergy.value = 0.55;
  // three.js encodes sprite colours only when it draws straight to the screen.
  for (const sprite of [core, ...lampSprites]) sprite.material.color.convertLinearToSRGB();

  const target = (w: number, h: number, samples = 0) =>
    new THREE.WebGLRenderTarget(w, h, { type: THREE.HalfFloatType, depthBuffer: false, samples });
  const exposed = target(width, height, 4);
  const summed = target(width, height);

  const quad = new THREE.Mesh(new THREE.PlaneGeometry(2, 2));
  quad.frustumCulled = false;
  const flat = new THREE.OrthographicCamera(-1, 1, 1, -1, 0, 1);
  const pass = (material: THREE.Material, to: THREE.WebGLRenderTarget | null, clear = true) => {
    quad.material = material;
    renderer.setRenderTarget(to);
    if (clear) renderer.clear();
    renderer.render(quad, flat);
  };

  // The long exposure.
  const add = new THREE.ShaderMaterial({
    uniforms: { uImage: { value: exposed.texture }, uGain: { value: 1 } },
    vertexShader: QUAD_VERTEX,
    fragmentShader: /* glsl */ `
      varying vec2 vUv;
      uniform sampler2D uImage;
      uniform float uGain;
      void main() { gl_FragColor = vec4(texture2D(uImage, vUv).rgb * uGain, 1.0); }
    `,
    transparent: true,
    blending: THREE.CustomBlending,
    blendSrc: THREE.OneFactor,
    blendDst: THREE.OneFactor,
    depthTest: false,
    depthWrite: false,
  });
  renderer.setClearColor(0x000000, 0);
  renderer.setRenderTarget(summed);
  renderer.clear();
  // The wheel first, then the sparks on their own: they are small and moving, so
  // they need more light than the disc to leave a streak.
  for (const [showSparks, gain, sweep] of [[false, 1, SWEEP], [true, 7, SWEEP * 0.5]] as const) {
    for (const part of wheel.children) part.visible = (part === sparkCloud) === showSparks;
    add.uniforms.uGain.value = gain / EXPOSURES;
    for (let i = 0; i < EXPOSURES; i++) {
      const at = i / (EXPOSURES - 1);
      uniforms.uSpin.value = SHARE_SPIN - sweep * (1 - at);
      uniforms.uTime.value = 40 + SHUTTER * at;
      rim.rotation.z = SHARE_SPIN;
      renderer.setRenderTarget(exposed);
      renderer.clear();
      renderer.render(scene, camera);
      pass(add, summed, false);
    }
  }

  // Bloom at three sizes.
  const blur = (source: THREE.Texture, shrink: number, spread: number, knee: number) => {
    const [w, h] = [Math.round(width / shrink), Math.round(height / shrink)];
    const [across, down] = [target(w, h), target(w, h)];
    const material = (image: THREE.Texture, x: number, y: number, cut: number) =>
      new THREE.ShaderMaterial({
        uniforms: { uImage: { value: image }, uStep: { value: new THREE.Vector2(x, y) }, uKnee: { value: cut } },
        vertexShader: QUAD_VERTEX,
        fragmentShader: BLUR_FRAGMENT,
        depthTest: false,
      });
    pass(material(source, spread / w, 0, knee), across);
    pass(material(across.texture, 0, spread / h, 0), down);
    return down.texture;
  };
  const near = blur(summed.texture, 2, 1, 0.12);
  const mid = blur(near, 6, 1, 0);
  const far = blur(mid, 14, 1.3, 0);

  const vec = (value: readonly number[]) => new THREE.Vector3(value[0], value[1], value[2]);
  pass(
    new THREE.ShaderMaterial({
      uniforms: {
        uImage: { value: summed.texture },
        uNear: { value: near },
        uMid: { value: mid },
        uFar: { value: far },
        uAirA: { value: vec(rgb(hex[1])) },
        uAirB: { value: vec(rgb(hex[2])) },
        uAirC: { value: vec(rgb(hex[3])) },
        uInk: { value: vec(rgb("#05060f")) },
        uHub: { value: new THREE.Vector2(SHARE_POSE.x / ART_WIDTH, 1 - SHARE_POSE.y / ART_HEIGHT) },
      },
      vertexShader: QUAD_VERTEX,
      fragmentShader: FINISH_FRAGMENT,
      depthTest: false,
    }),
    null,
  );

  const small = document.createElement("canvas");
  small.width = ART_WIDTH;
  small.height = ART_HEIGHT;
  const context = small.getContext("2d");
  if (!context) throw new Error("2D canvas context unavailable");
  context.imageSmoothingQuality = "high";
  context.drawImage(renderer.domElement, 0, 0, ART_WIDTH, ART_HEIGHT);
  renderer.dispose();
  renderer.forceContextLoss();
  return small.toDataURL("image/jpeg", 0.9);
}

Object.assign(window, { renderShareArt });
