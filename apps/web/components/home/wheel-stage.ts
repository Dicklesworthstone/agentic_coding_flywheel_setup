import * as THREE from "three";

/**
 * What every live wheel on the site needs around its scene: the renderer, the
 * frame loop, and the rules for when not to run it.
 *
 * - The loop stops while the wheel is off screen or the tab is hidden.
 * - Resolution drops once if the first two seconds run slow. If it is still a
 *   slideshow after that, the wheel holds still instead of eating the CPU.
 * - Reduced motion and software rendering draw a frame only when asked.
 * - Without WebGL, or once its context is lost, the page's CSS poster shows.
 */

/** "off" shows the poster; "still" is a wheel that only moves when asked. */
export type WheelState = "off" | "still" | "spinning";

export interface Stage {
  readonly renderer: THREE.WebGLRenderer;
  readonly scene: THREE.Scene;
  readonly camera: THREE.PerspectiveCamera;
  /** Aborted when the wheel is taken down; pass it to every listener. */
  readonly signal: AbortSignal;
  /** Size of the wheel's element in CSS pixels, current from `layout` on. */
  readonly width: number;
  readonly height: number;
  readonly pixelRatio: number;
  /** False for reduced motion, software rendering, or a machine too slow for it. */
  readonly canSpin: boolean;
  /** Whether frames are being drawn right now. */
  readonly running: boolean;
  /** Lays out and draws again now, for a change the stage can't see. Not during `build`. */
  refresh(): void;
  /** Draws frames again after a `step` that came to rest. */
  wake(): void;
}

export interface StageScene {
  /**
   * Gets ready whatever isn't in `scene` but is drawn all the same. It runs once, after the first
   * `layout`, and nothing is drawn until it's done.
   */
  prepare?(): Promise<unknown>;
  layout(): void;
  draw(): void;
  /** Moves the wheel on by `dt` seconds and draws it. False once it has come to rest: no more frames until `wake`. */
  step(dt: number, now: number): boolean | void;
  /** Back on screen after `away` seconds. */
  resume?(away: number): void;
  /** The wheel will not spin again; put everything in its resting state. */
  settle?(): void;
  dispose(): void;
}

interface StageOptions {
  /** Field of view in degrees. */
  fov: number;
  /** For a scene with solid things in it. The wheels are all light, so they go without. */
  depth?: boolean;
  /** For a scene too heavy to draw even once on a CPU, which gets the poster instead. */
  gpuOnly?: boolean;
  reducedMotion: boolean;
  onState: (state: WheelState) => void;
}

/** A context, and whether it runs on a real GPU. Null without WebGL 2. */
function openContext(canvas: HTMLCanvasElement, depth: boolean) {
  const context = canvas.getContext("webgl2", { alpha: true, antialias: true, depth });
  if (!context) return null;
  // Chrome doesn't admit to a software renderer through
  // `failIfMajorPerformanceCaveat`, so go by its name.
  const info = context.getExtension("WEBGL_debug_renderer_info");
  const name = String(context.getParameter(info ? info.UNMASKED_RENDERER_WEBGL : context.RENDERER));
  return { context, software: /swiftshader|llvmpipe|softpipe|software|basic render/i.test(name) };
}

const ray = new THREE.Raycaster();
const plane = new THREE.Plane();
const normal = new THREE.Vector3();
const hit = new THREE.Vector3();
const ndc = new THREE.Vector2();

/** Where on the wheel's plane the pointer is: the angle round the hub and the distance from it. */
export function pointOnWheel(
  pointer: { clientX: number; clientY: number },
  box: DOMRect,
  camera: THREE.Camera,
  wheel: THREE.Object3D,
): { angle: number; radius: number } | null {
  ndc.set(((pointer.clientX - box.left) / box.width) * 2 - 1, 1 - ((pointer.clientY - box.top) / box.height) * 2);
  ray.setFromCamera(ndc, camera);
  normal.set(0, 0, 1).transformDirection(wheel.matrixWorld);
  plane.setFromNormalAndCoplanarPoint(normal, wheel.position);
  if (!ray.ray.intersectPlane(plane, hit)) return null;
  wheel.worldToLocal(hit);
  return { angle: Math.atan2(hit.y, hit.x), radius: Math.hypot(hit.x, hit.y) };
}

/** The short way round from one angle to another. */
export function turnBetween(from: number, to: number): number {
  return Math.atan2(Math.sin(to - from), Math.cos(to - from));
}

interface GripOptions {
  signal: AbortSignal;
  /** Radians per second. */
  maxSpeed: number;
  /** Whether the wheel can be turned at the moment. */
  ready: () => boolean;
  /** The angle round the hub of what's under the pointer. */
  angleAt: (event: PointerEvent) => number | undefined;
  /** Turns the wheel by an angle, at so many radians per second. */
  turn: (angle: number, speed: number) => void;
}

/**
 * Lets a wheel be turned by hand: what's under the pointer stays under it. Its
 * element has `data-grabbing` meanwhile.
 */
export function gripWheel(root: HTMLElement, { signal, maxSpeed, ready, angleAt, turn }: GripOptions): { readonly held: boolean } {
  let grip: { id: number; angle: number; at: number } | null = null;
  const release = () => {
    grip = null;
    delete root.dataset.grabbing;
  };
  root.addEventListener(
    "pointerdown",
    (event) => {
      if (!ready() || event.button !== 0 || !event.isPrimary) return;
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
      // Held to the top speed near the hub, where a small move crosses a wide angle.
      const dt = Math.max(event.timeStamp - grip.at, 8) / 1000;
      const limit = maxSpeed * 1.6 * dt;
      const by = Math.min(Math.max(turnBetween(grip.angle, angle), -limit), limit);
      grip = { id: grip.id, angle, at: event.timeStamp };
      turn(by, by / dt);
    },
    { signal, passive: true },
  );
  for (const end of ["pointerup", "pointercancel"] as const) {
    root.addEventListener(end, (event) => event.pointerId === grip?.id && release(), { signal });
  }
  signal.addEventListener("abort", release);
  return {
    get held() {
      return grip !== null;
    },
  };
}

/**
 * Moves one of a scene's labels, telling the page only what has changed. `rest`
 * is the part of its transform that stays the same. A label that can't be seen
 * is left where it was, and put in its place when it comes back.
 */
export function labelMover(label: HTMLElement, rest = "") {
  let shown = -1;
  let placed = "";
  return (x: number, y: number, opacity: number, scale = 1) => {
    const show = Math.round(opacity * 1000) / 1000;
    if (show !== shown) {
      shown = show;
      label.style.opacity = String(show);
    }
    if (!show) return;
    const place = `translate3d(${Math.round(x * 10) / 10}px, ${Math.round(y * 10) / 10}px, 0)${rest}${scale === 1 ? "" : ` scale(${Math.round(scale * 1000) / 1000})`}`;
    if (place === placed) return;
    placed = place;
    label.style.transform = place;
  };
}

/**
 * A processor that has to do a graphics card's work takes a good part of a second to get each
 * material ready, the first time it's drawn, and the page can't show anything new meanwhile. So
 * every material gets that first drawing here, one pixel of one triangle, with room for the page in between.
 */
async function warmUp(scene: THREE.Scene, camera: THREE.Camera, renderer: THREE.WebGLRenderer, signal: AbortSignal) {
  const gl = renderer.getContext() as WebGL2RenderingContext;
  const users = new Map<unknown, THREE.Object3D[]>();
  const restore: (() => void)[] = [];
  scene.traverse((part) => {
    if (!("material" in part && "geometry" in part)) return;
    users.set(part.material, [...(users.get(part.material) ?? []), part]);
    const { frustumCulled } = part;
    const geometry = part.geometry as THREE.BufferGeometry;
    const { start, count } = geometry.drawRange;
    restore.push(() => {
      part.layers.enable(0);
      part.frustumCulled = frustumCulled;
      geometry.setDrawRange(start, count);
    });
    part.layers.disableAll();
    // Nothing is in its place yet, so all of it counts as in view.
    part.frustumCulled = false;
    geometry.setDrawRange(0, 3);
  });
  renderer.setScissor(0, 0, 1, 1);
  renderer.setScissorTest(true);
  for (const parts of users.values()) {
    for (const part of parts) part.layers.enable(0);
    renderer.render(scene, camera);
    for (const part of parts) part.layers.disable(0);
    const drawn = gl.fenceSync(gl.SYNC_GPU_COMMANDS_COMPLETE, 0);
    gl.flush();
    do await new Promise(requestAnimationFrame);
    while (!signal.aborted && drawn && gl.getSyncParameter(drawn, gl.SYNC_STATUS) === gl.UNSIGNALED);
    if (signal.aborted) return;
  }
  // Last one first: what two parts share goes back to how the first of them found it.
  for (const undo of restore.reverse()) undo();
  renderer.setScissorTest(false);
}

/** Puts a canvas behind `root`'s children and runs a scene in it. Returns its cleanup. */
export function openStage(
  root: HTMLElement,
  options: StageOptions,
  build: (stage: Stage) => StageScene,
): (() => void) | undefined {
  const canvas = document.createElement("canvas");
  const opened = openContext(canvas, options.depth ?? false);
  if (!opened) return undefined;
  const giveBack = () => opened.context.getExtension("WEBGL_lose_context")?.loseContext();
  if (options.gpuOnly && opened.software) {
    giveBack();
    return undefined;
  }
  // The context takes a phone about as long as the scene does, so a scroll or a tap can come in between.
  let close = giveBack;
  const timer = window.setTimeout(() => {
    close = runStage(root, canvas, opened, options, build);
  });
  return () => {
    window.clearTimeout(timer);
    close();
  };
}

function runStage(
  root: HTMLElement,
  canvas: HTMLCanvasElement,
  opened: NonNullable<ReturnType<typeof openContext>>,
  { fov, reducedMotion, onState }: StageOptions,
  build: (stage: Stage) => StageScene,
): () => void {
  const renderer = new THREE.WebGLRenderer({ canvas, context: opened.context });
  const controller = new AbortController();
  const { signal } = controller;

  let canSpin = !reducedMotion && !opened.software;
  let pixelRatio = Math.min(window.devicePixelRatio, 1.75);
  let width = 1;
  let height = 1;
  let raf = 0;
  let last = 0;
  let stoppedAt = 0;
  let onScreen = true;
  let atRest = false;
  let lost = false;
  /** Whether the whole scene can be drawn without holding up the page. */
  let warm = false;
  /** Drawings asked for before that. A scene can move on a little with each one, so they're all made up for. */
  let owed = 1;
  /** The trial run that decides the resolution, until it is over. */
  let trial: { seconds: number; frames: number; slow: number } | null = { seconds: 0, frames: 0, slow: 0 };

  renderer.setPixelRatio(pixelRatio);
  renderer.setClearColor(0x000000, 0);
  canvas.style.cssText = "position:absolute;inset:0;width:100%;height:100%";
  canvas.setAttribute("aria-hidden", "true");
  root.prepend(canvas);

  const scene = new THREE.Scene();
  const camera = new THREE.PerspectiveCamera(fov, 1, 0.1, 100);
  const layout = () => {
    width = Math.max(root.clientWidth, 1);
    height = Math.max(root.clientHeight, 1);
    renderer.setSize(width, height, false);
    camera.aspect = width / height;
    camera.updateProjectionMatrix();
    view.layout();
  };
  const refresh = () => {
    // Taking the page away is a change of size too, and comes before the cleanup.
    if (lost || !root.isConnected) return;
    if (!warm) {
      owed += 1;
      return;
    }
    layout();
    view.draw();
  };
  const view = build({
    renderer,
    scene,
    camera,
    signal,
    get width() {
      return width;
    },
    get height() {
      return height;
    },
    get pixelRatio() {
      return pixelRatio;
    },
    get canSpin() {
      return canSpin;
    },
    get running() {
      return raf !== 0;
    },
    refresh,
    wake() {
      atRest = false;
      sync();
    },
  });

  const report = () => onState(lost || !warm ? "off" : canSpin ? "spinning" : "still");

  const sync = () => {
    const run = canSpin && warm && !lost && !atRest && onScreen && document.visibilityState === "visible";
    if (run && !raf) {
      if (stoppedAt) view.resume?.((performance.now() - stoppedAt) / 1000);
      last = 0;
      raf = requestAnimationFrame(loop);
    } else if (!run && raf) {
      cancelAnimationFrame(raf);
      raf = 0;
      stoppedAt = performance.now();
    }
  };

  const judgePace = (elapsed: number) => {
    if (!trial) return;
    trial.seconds += elapsed;
    trial.frames += 1;
    if (elapsed > (pixelRatio > 1 ? 1 / 38 : 1 / 20)) trial.slow += 1;
    // One long stall while the page loads says nothing about the wheel.
    if (trial.seconds < 2 || trial.frames < 15) return;
    const slow = trial.slow / trial.frames > 0.58;
    trial = null;
    if (slow && pixelRatio > 1) {
      pixelRatio = 1;
      renderer.setPixelRatio(1);
      refresh();
      trial = { seconds: 0, frames: 0, slow: 0 };
    } else if (slow) {
      canSpin = false;
      view.settle?.();
      sync();
      view.draw();
      report();
    }
  };

  function loop(now: number) {
    raf = requestAnimationFrame(loop);
    const elapsed = last ? (now - last) / 1000 : 1 / 60;
    last = now;
    if (view.step(Math.min(elapsed, 0.05), now) === false) {
      atRest = true;
      sync();
    }
    judgePace(elapsed);
  }

  layout();
  // A graphics card's driver gets the materials ready beside the page's own work. Drawing them
  // before that would have the page wait for it.
  const ready = opened.software ? warmUp(scene, camera, renderer, signal) : renderer.compileAsync(scene, camera);
  void Promise.all([ready, view.prepare?.()]).then(() => {
    if (signal.aborted) return;
    warm = true;
    for (; owed > 0; owed -= 1) refresh();
    sync();
    report();
  });

  document.addEventListener("visibilitychange", sync, { signal });
  const seen = new IntersectionObserver((entries) => {
    onScreen = entries[entries.length - 1].isIntersecting;
    sync();
  });
  seen.observe(root);
  // Resizing clears the canvas, so it is redrawn before the browser paints. The
  // first report is of the size just drawn, and a second drawing takes a CPU seconds.
  const resized = new ResizeObserver(() => {
    if (root.clientWidth !== width || root.clientHeight !== height) refresh();
  });
  resized.observe(root);

  canvas.addEventListener(
    "webglcontextlost",
    () => {
      lost = true;
      // A dead canvas can paint white, so it goes at once.
      canvas.style.visibility = "hidden";
      sync();
      report();
    },
    { signal },
  );
  canvas.addEventListener(
    "webglcontextrestored",
    () => {
      lost = false;
      canvas.style.visibility = "";
      refresh();
      sync();
      report();
    },
    { signal },
  );

  return () => {
    controller.abort();
    cancelAnimationFrame(raf);
    seen.disconnect();
    resized.disconnect();
    view.dispose();
    renderer.dispose();
    // Browsers allow about 16 live contexts, and each visit opens one.
    opened.context.getExtension("WEBGL_lose_context")?.loseContext();
    canvas.remove();
  };
}
