import * as THREE from "three";

/**
 * The flywheel itself: a disc of light with coloured lamps on its rim, energy
 * arcing between them and sparks coming off the edge. The landing page spins
 * it live (flywheel-canvas.tsx); scripts/render-share-art.mjs renders stills of
 * the same scene for the share cards.
 */

const TAU = Math.PI * 2;
export const RIM = 5;

/** Five hues around the disc, each as linear RGB. */
export type WheelHues = readonly [Rgb, Rgb, Rgb, Rgb, Rgb];
type Rgb = readonly [number, number, number];

/** The site's spectrum: cyan, blue, violet, magenta, amber. */
export const SPECTRUM: WheelHues = [
  [0.02, 0.86, 0.92],
  [0.24, 0.5, 1.0],
  [0.58, 0.28, 1.0],
  [1.0, 0.25, 0.72],
  [1.0, 0.62, 0.18],
];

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
  uniform vec3 uHues[5];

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

  // The five hues wrapped into a colour wheel.
  vec3 spectrum(float t) {
    t = fract(t) * 5.0;
    vec3 c = mix(uHues[0], uHues[1], smoothstep(0.0, 1.0, t));
    c = mix(c, uHues[2], smoothstep(1.0, 2.0, t));
    c = mix(c, uHues[3], smoothstep(2.0, 3.0, t));
    c = mix(c, uHues[4], smoothstep(3.0, 4.0, t));
    return mix(c, uHues[0], smoothstep(4.0, 5.0, t));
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
    col += uHues[0] * vec3(1.0, 0.87, 0.98) * exp(-r * 7.5) * (0.75 + 0.12 * sin(uTime * 1.6));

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
  uniform float uIgnition;
  uniform vec3 uFrom;
  uniform vec3 uTo;
  void main() {
    // Each arc grows out of its first lamp as the wheel lights up.
    float reach = smoothstep(vUv.x - 0.06, vUv.x, uIgnition * 1.06);
    float ends = smoothstep(0.0, 0.10, vUv.x) * smoothstep(1.0, 0.90, vUv.x) * reach;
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
  uniform vec3 uHues[5];
  void main() {
    float d = length(gl_PointCoord - 0.5) * 2.0;
    if (d > 1.0) discard;
    vec3 c = uHues[int(floor(vHue * 4.999))];
    float glow = pow(1.0 - d, 2.4);
    gl_FragColor = vec4(mix(c, vec3(1.0), glow * 0.6), glow * smoothstep(0.0, 0.06, vLife) * pow(1.0 - vLife, 1.5));
  }
`;

function canvasTexture(size: number, draw: (ctx: CanvasRenderingContext2D) => void): THREE.CanvasTexture {
  const canvas = document.createElement("canvas");
  canvas.width = size;
  canvas.height = size;
  const ctx = canvas.getContext("2d");
  if (!ctx) throw new Error("2D canvas context unavailable");
  draw(ctx);
  return new THREE.CanvasTexture(canvas);
}

function glowTexture(): THREE.CanvasTexture {
  return canvasTexture(128, (ctx) => {
    const g = ctx.createRadialGradient(64, 64, 0, 64, 64, 64);
    g.addColorStop(0, "rgba(255,255,255,1)");
    g.addColorStop(0.12, "rgba(255,255,255,0.95)");
    g.addColorStop(0.24, "rgba(255,255,255,0.38)");
    g.addColorStop(0.55, "rgba(255,255,255,0.09)");
    g.addColorStop(1, "rgba(255,255,255,0)");
    ctx.fillStyle = g;
    ctx.fillRect(0, 0, 128, 128);
  });
}

/** The site's prompt mark, for the hub. */
function promptTexture(): THREE.CanvasTexture {
  const texture = canvasTexture(256, (ctx) => {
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
  });
  texture.colorSpace = THREE.SRGBColorSpace;
  return texture;
}

/** Pairs of rim positions (out of ten) that trade energy, chosen so no two arcs overlap. */
const ARCS: readonly [number, number][] = [
  [0, 3], [1, 8], [2, 5], [3, 7], [4, 9], [6, 1], [7, 0], [5, 8],
];

interface ArcUniforms {
  uTime: { value: number };
  uEnergy: { value: number };
  /** How far along each arc has grown, from 0 to 1. */
  uIgnition: { value: number };
}

/** A shape for `buildArc`: a tube bowed out of the wheel's plane between two points on it. */
export function arcGeometry(from: THREE.Vector3, to: THREE.Vector3, radius = 0.018): THREE.TubeGeometry {
  const mid = from.clone().add(to).multiplyScalar(0.28);
  mid.z = 1.1 + from.distanceTo(to) * 0.2;
  return new THREE.TubeGeometry(new THREE.QuadraticBezierCurve3(from, mid, to), 72, radius, 5, false);
}

/** A lamp's colour as the arc shader wants it. */
export function arcTint(hex: string): THREE.Color {
  return new THREE.Color(hex).convertLinearToSRGB();
}

/** An arc of light, with pulses running from its first end to its second. */
export function buildArc(uniforms: ArcUniforms, geometry: THREE.BufferGeometry, from: THREE.Color, to: THREE.Color, phase: number) {
  return new THREE.Mesh(
    geometry,
    new THREE.ShaderMaterial({
      transparent: true,
      depthWrite: false,
      depthTest: false,
      blending: THREE.AdditiveBlending,
      uniforms: {
        uTime: uniforms.uTime,
        uEnergy: uniforms.uEnergy,
        uIgnition: uniforms.uIgnition,
        uPhase: { value: phase },
        uFrom: { value: from },
        uTo: { value: to },
      },
      vertexShader: ARC_VERTEX,
      fragmentShader: ARC_FRAGMENT,
    }),
  );
}

export interface WheelOptions {
  /** Colours of the lamps, evenly spaced round the rim. Ten lamps also get arcs. */
  lamps: readonly string[];
  /** How far out each lamp sits, as a fraction of the rim. All on the rim by default. */
  reach?: readonly number[];
  hues?: WheelHues;
  sparks: number;
  /** Whether the prompt mark floats over the hub. */
  mark?: boolean;
  /** Seeded by the share-art script so its renders repeat. */
  random?: () => number;
}

export function buildWheel({ lamps, reach, hues = SPECTRUM, sparks, mark = true, random = Math.random }: WheelOptions) {
  const disposables: { dispose: () => void }[] = [];
  const keep = <T extends { dispose: () => void }>(item: T): T => {
    disposables.push(item);
    return item;
  };

  const uniforms = {
    uTime: { value: 0 },
    uSpin: { value: 0.6 },
    uEnergy: { value: 0 },
    /** 0 before the lamps are lit, 1 once the arcs are fully drawn. */
    uIgnition: { value: 1 },
    uHues: { value: hues.map((rgb) => new THREE.Vector3(...rgb)) },
  };
  const sparkSize = { value: 60 };
  const additive = {
    transparent: true,
    depthWrite: false,
    depthTest: false,
    blending: THREE.AdditiveBlending,
  } as const;

  const wheel = new THREE.Group();
  wheel.add(
    new THREE.Mesh(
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
    ),
  );

  // Everything bolted to the rim turns together.
  const rim = new THREE.Group();
  wheel.add(rim);
  const glow = keep(glowTexture());
  const anchors = lamps.map((_, i) => {
    const a = (i / lamps.length) * TAU;
    const r = RIM * (reach?.[i] ?? 1);
    return new THREE.Vector3(Math.cos(a) * r, Math.sin(a) * r, 0);
  });
  const lampSprites = lamps.map((hex, i) => {
    const sprite = new THREE.Sprite(
      keep(new THREE.SpriteMaterial({ ...additive, map: glow, color: new THREE.Color(hex) })),
    );
    sprite.position.copy(anchors[i]);
    sprite.scale.setScalar(LAMP_SIZE);
    rim.add(sprite);
    return sprite;
  });

  // The hub: a bright core with the prompt mark facing the viewer.
  const [r, g, b] = hues[0];
  const core = new THREE.Sprite(
    keep(
      new THREE.SpriteMaterial({
        ...additive,
        map: glow,
        color: new THREE.Color().setRGB(0.1 + r * 0.35, g * 0.72, b * 0.84, THREE.SRGBColorSpace),
        opacity: 0.8,
      }),
    ),
  );
  core.scale.setScalar(3.6);
  wheel.add(core);
  if (mark) {
    const prompt = new THREE.Sprite(keep(new THREE.SpriteMaterial({ ...additive, map: keep(promptTexture()) })));
    prompt.scale.setScalar(1.7);
    prompt.position.z = 0.25;
    wheel.add(prompt);
  }

  if (lamps.length === 10) {
    const tints = lamps.map(arcTint);
    ARCS.forEach(([from, to], i) => {
      const arc = buildArc(uniforms, keep(arcGeometry(anchors[from], anchors[to])), tints[from], tints[to], i * 0.37);
      keep(arc.material);
      rim.add(arc);
    });
  }

  const seeds = new Float32Array(sparks * 4);
  for (let i = 0; i < seeds.length; i++) seeds[i] = random();
  const sparkGeometry = keep(new THREE.BufferGeometry());
  sparkGeometry.setAttribute("position", new THREE.BufferAttribute(new Float32Array(sparks * 3), 3));
  sparkGeometry.setAttribute("aSeed", new THREE.BufferAttribute(seeds, 4));
  const sparkCloud = new THREE.Points(
    sparkGeometry,
    keep(
      new THREE.ShaderMaterial({
        ...additive,
        uniforms: { ...uniforms, uSize: sparkSize },
        vertexShader: SPARK_VERTEX,
        fragmentShader: SPARK_FRAGMENT,
      }),
    ),
  );
  sparkCloud.frustumCulled = false;
  wheel.add(sparkCloud);

  return {
    wheel,
    rim,
    anchors,
    lampSprites,
    core,
    sparkCloud,
    uniforms,
    sparkSize,
    dispose: () => {
      for (const item of disposables) item.dispose();
    },
  };
}

/** A lamp's resting size, in world units. */
export const LAMP_SIZE = 1.5;
