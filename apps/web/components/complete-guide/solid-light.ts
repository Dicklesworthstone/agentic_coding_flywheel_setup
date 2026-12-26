import * as THREE from "three";

/**
 * The metal the two guides' covers are made of: dark, lit by a studio nobody
 * sees, with a channel of light let into it. The core guide's gyroscope and the
 * complete guide's engine are both turned from this.
 */

const TAU = Math.PI * 2;

const VERTEX = /* glsl */ `
  attribute float aGlow;
  attribute float aTurn;
  varying vec3 vNormal;
  varying vec3 vView;
  varying float vGlow;
  varying float vTurn;
  void main() {
    vec4 at = modelViewMatrix * vec4(position, 1.0);
    vNormal = normalMatrix * normal;
    vView = -at.xyz;
    vGlow = aGlow;
    vTurn = aTurn;
    gl_Position = projectionMatrix * at;
  }
`;

/** Whatever goes round in the channel: a bright, rounded head with a tail behind it. */
const TRAVELLING = /* glsl */ `
  uniform float uPulses;
  uniform float uPace;
  uniform float uTail;
  float travelling() {
    float at = fract(uTime * uPace - vTurn * uPulses);
    return pow(at, uTail) * smoothstep(1.0, 0.9, at) * 1.8;
  }
`;

const METAL_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec3 vNormal;
  varying vec3 vView;
  varying float vGlow;
  varying float vTurn;
  uniform vec3 uTint;
  uniform float uTime;
  uniform float uLit;
  ${TRAVELLING}

  // The studio, in the camera's directions: a long lamp overhead, a cyan one to
  // the left, a magenta one to the right and a low violet one behind you.
  vec3 studio(vec3 d) {
    float level = smoothstep(0.85, 0.05, abs(d.y - 0.05));
    float top = smoothstep(0.42, 0.7, d.y) * smoothstep(1.0, 0.8, d.y) * (0.75 + 0.25 * sin(d.x * 7.0));
    float left = smoothstep(0.45, 0.95, -d.x) * level;
    float right = smoothstep(0.45, 0.95, d.x) * level;
    float low = smoothstep(0.3, 0.9, -d.y) * 0.3;
    return vec3(0.92, 0.96, 1.0) * top
      + vec3(0.08, 0.86, 0.94) * left * 0.85
      + vec3(1.0, 0.36, 0.76) * right * 0.75
      + vec3(0.45, 0.32, 1.0) * low;
  }

  void main() {
    vec3 n = normalize(vNormal);
    vec3 v = normalize(vView);
    if (!gl_FrontFacing) n = -n;
    float facing = max(dot(n, v), 0.0);
    vec3 shine = studio(reflect(-v, n));
    float edge = pow(1.0 - facing, 3.0);
    vec3 colour = mix(vec3(0.03, 0.036, 0.085), uTint * 0.34, 0.72) * (0.45 + 0.85 * facing);
    colour += shine * mix(vec3(0.62), uTint, 0.55) * (0.6 + 0.34 * uLit);
    colour += uTint * edge * (0.42 + 0.5 * uLit);
    float pulse = travelling();
    vec3 light = uTint * (0.62 + 0.75 * uLit) + mix(uTint, vec3(1.0), 0.7) * pulse * (1.0 + 0.4 * uLit);
    gl_FragColor = vec4(mix(colour, light, vGlow), 1.0);
  }
`;

const HALO_FRAGMENT = /* glsl */ `
  precision highp float;
  varying vec3 vNormal;
  varying vec3 vView;
  varying float vTurn;
  uniform vec3 uTint;
  uniform float uTime;
  uniform float uLit;
  ${TRAVELLING}
  void main() {
    float through = abs(dot(normalize(vNormal), normalize(vView)));
    gl_FragColor = vec4(uTint, pow(through, 3.4) * (0.11 + 0.24 * uLit + 0.26 * travelling()));
  }
`;

export interface SolidOptions {
  /** Three numbers from 0 to 1. */
  tint: THREE.Color;
  time: { value: number };
  /** How many lights go round in the channel, how fast (turns a second), and how short their tails are. */
  pulses?: number;
  pace?: number;
  tail?: number;
}

/** A material for a solid part and one for the glow round its channel, which light up together. */
export function solidMaterials({ tint, time, pulses = 1, pace = 0.1, tail = 6 }: SolidOptions) {
  const uniforms = {
    uTint: { value: tint },
    uTime: time,
    uLit: { value: 0 },
    uPulses: { value: pulses },
    uPace: { value: pace * pulses },
    uTail: { value: tail },
  };
  return {
    lit: uniforms.uLit,
    metal: new THREE.ShaderMaterial({ uniforms, vertexShader: VERTEX, fragmentShader: METAL_FRAGMENT, side: THREE.DoubleSide }),
    halo: new THREE.ShaderMaterial({
      uniforms,
      vertexShader: VERTEX,
      fragmentShader: HALO_FRAGMENT,
      transparent: true,
      depthWrite: false,
      blending: THREE.AdditiveBlending,
    }),
  };
}

/** One face of a turned part: from a point of its section to the next, as [radius, depth]. */
interface Face {
  from: readonly [number, number];
  to: readonly [number, number];
  glow: boolean;
}

export interface RingShape {
  inner: number;
  outer: number;
  /** From the front face to the back one. */
  depth: number;
  /** How wide the cut-off edges are. */
  bevel: number;
  /** Width of the channel of light round the outside, and of one in the front and back faces. */
  channel?: number;
  faceChannel?: number;
  segments?: number;
}

/** A ring with square shoulders, cut-off edges and channels of light. Its axis is z. */
export function ringGeometry({ inner, outer, depth, bevel, channel = 0, faceChannel = 0, segments = 180 }: RingShape): THREE.BufferGeometry {
  const half = depth / 2;
  const faces: Face[] = [];
  const add = (from: Face["from"], to: Face["to"], glow = false) => faces.push({ from, to, glow });
  const side = (z: number, back: boolean) => {
    const start = back ? outer - bevel : inner + bevel;
    const end = back ? inner + bevel : outer - bevel;
    if (!faceChannel) return add([start, z], [end, z]);
    const middle = (start + end) / 2;
    const reach = (Math.sign(end - start) * faceChannel) / 2;
    add([start, z], [middle - reach, z]);
    add([middle - reach, z], [middle + reach, z], true);
    add([middle + reach, z], [end, z]);
  };
  side(half, false);
  add([outer - bevel, half], [outer, half - bevel]);
  add([outer, half - bevel], [outer, channel / 2]);
  if (channel) add([outer, channel / 2], [outer, -channel / 2], true);
  add([outer, -channel / 2], [outer, bevel - half]);
  add([outer, bevel - half], [outer - bevel, -half]);
  side(-half, true);
  add([inner + bevel, -half], [inner, bevel - half]);
  add([inner, bevel - half], [inner, half - bevel]);
  add([inner, half - bevel], [inner + bevel, half]);
  return turned(faces, segments);
}

function turned(faces: readonly Face[], segments: number): THREE.BufferGeometry {
  const position: number[] = [];
  const normal: number[] = [];
  const glow: number[] = [];
  const turn: number[] = [];
  const index: number[] = [];
  for (const { from, to, glow: isLit } of faces) {
    const along = [to[0] - from[0], to[1] - from[1]];
    const length = Math.hypot(...along);
    if (length < 1e-6) continue;
    // Outwards is to the left of the way round the section, which starts at the front and goes out.
    const [outwards, forwards] = [-along[1] / length, along[0] / length];
    const start = position.length / 3;
    for (let i = 0; i <= segments; i++) {
      const angle = (i / segments) * TAU;
      const [cos, sin] = [Math.cos(angle), Math.sin(angle)];
      for (const [radius, z] of [from, to]) {
        position.push(cos * radius, sin * radius, z);
        normal.push(cos * outwards, sin * outwards, forwards);
        glow.push(isLit ? 1 : 0);
        turn.push(i / segments);
      }
      if (i === segments) break;
      const at = start + i * 2;
      index.push(at, at + 1, at + 2, at + 2, at + 1, at + 3);
    }
  }
  return withParts(position, normal, glow, turn, index);
}

function withParts(position: number[], normal: number[], glow: number[], turn: number[], index: number[]) {
  const geometry = new THREE.BufferGeometry();
  geometry.setAttribute("position", new THREE.Float32BufferAttribute(position, 3));
  geometry.setAttribute("normal", new THREE.Float32BufferAttribute(normal, 3));
  geometry.setAttribute("aGlow", new THREE.Float32BufferAttribute(glow, 1));
  geometry.setAttribute("aTurn", new THREE.Float32BufferAttribute(turn, 1));
  geometry.setIndex(index);
  return geometry;
}

/** Any geometry of three.js, ready for the solid materials, all metal or all light. */
export function asSolid(geometry: THREE.BufferGeometry, isLit = false): THREE.BufferGeometry {
  const { count } = geometry.getAttribute("position");
  geometry.setAttribute("aGlow", new THREE.Float32BufferAttribute(new Float32Array(count).fill(isLit ? 1 : 0), 1));
  geometry.setAttribute("aTurn", new THREE.Float32BufferAttribute(new Float32Array(count), 1));
  return geometry;
}

/** The soft tube of light round a channel. */
export function haloGeometry(radius: number, thickness: number, segments = 120): THREE.BufferGeometry {
  const torus = new THREE.TorusGeometry(radius, thickness, 12, segments);
  const uv = torus.getAttribute("uv");
  const turn = new Float32Array(uv.count);
  for (let i = 0; i < uv.count; i++) turn[i] = uv.getX(i);
  torus.setAttribute("aGlow", new THREE.Float32BufferAttribute(new Float32Array(uv.count), 1));
  torus.setAttribute("aTurn", new THREE.Float32BufferAttribute(turn, 1));
  return torus;
}

/** Throws away every geometry and material under `part`. */
export function disposeAll(part: THREE.Object3D) {
  part.traverse((child) => {
    if (!(child instanceof THREE.Mesh)) return;
    child.geometry.dispose();
    for (const material of [child.material].flat()) material.dispose();
  });
}
