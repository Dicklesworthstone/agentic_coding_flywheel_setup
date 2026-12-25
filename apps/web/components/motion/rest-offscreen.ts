import {
  AsyncMotionValueAnimation,
  Feature,
  JSAnimation,
  type MotionNodeOptions,
  NativeAnimation,
} from "framer-motion";

/*
 * Nothing moves while it can't be seen. An endless animation is paused while
 * it's well outside the viewport, and goes on from where it was just before
 * it comes back. CSS, SVG and framer-motion loops are all found as they start,
 * so the parts of a page don't have to do anything. One-shot animations are
 * left alone: they may be waiting for something else.
 */

/** Far enough outside the viewport that a loop is already moving when it's seen. */
const MARGIN = 200;

type Listener = (entry: IntersectionObserverEntry) => void;

interface Box {
  /** Who wants to know when this comes and goes, and the element each of them moves. */
  listeners: Map<Listener, Element>;
  /** How far the page had scrolled when this was measured... */
  at: number;
  /** ...and where it will have scrolled to when this comes or goes. */
  turns: number[];
  /** Stays put while its scene scrolls away. */
  isFixed?: boolean;
}

const boxes = new Map<Element, Box>();

/** The elements whose CSS and SVG loops have been found. */
const cssLoops = new WeakSet<Element>();
const smilLoops = new WeakSet<Element>();

/*
 * While a box is observed, the browser works out where it is in every frame it
 * makes. So a box is measured once, which tells how far the page can scroll
 * before it comes or goes, and is only measured again when that's happened or
 * the page has changed. In between, nothing is observed.
 */
let observer: IntersectionObserver | undefined;
const due = new Set<Element>();
let isMeasuring = false;
let hasScrolled = false;

/** Has some boxes measured in the next frame, or in the one after if it's busy. */
function measure(which: Iterable<Element>) {
  if (!due.size && !isMeasuring) queueMicrotask(observeDue);
  due.add(document.documentElement);
  for (const el of which) due.add(el);
}

function observeDue() {
  isMeasuring = true;
  observer ??= createObserver();
  for (const el of due) {
    // Starting again reports where it is now, even if nothing's changed.
    observer.unobserve(el);
    if (el.isConnected) observer.observe(el);
    else forget(el);
  }
  due.clear();
}

function createObserver() {
  const measureAll = () => measure(boxes.keys());
  // In the capture phase this hears every scroller on the page.
  const onScroll = ({ target }: Event) => {
    if (target !== document) measureAll();
    else if (isMeasuring) hasScrolled = true;
    else measurePassed();
  };
  document.addEventListener("scroll", onScroll, { capture: true, passive: true });
  window.addEventListener("resize", measureAll);
  // Whatever pushes a part of the page up or down changes the page's height.
  new ResizeObserver(measureAll).observe(document.documentElement);
  return new IntersectionObserver(report, { rootMargin: `${MARGIN}px` });
}

/** Measures the boxes that have come or gone since they were last measured. */
function measurePassed() {
  const now = window.scrollY;
  for (const [el, { at, turns }] of boxes) {
    if (turns.some((turn) => turn < at !== turn < now)) measure([el]);
  }
}

function report(entries: IntersectionObserverEntry[]) {
  // The page's own box says how far it had scrolled when the others were measured.
  const page = entries.find(({ target }) => target === document.documentElement);
  // The browser has just styled the page, and no listener has changed it yet. Asked
  // any sooner, while React is still adding elements, it would do all of that again.
  for (const { target } of entries) {
    const box = boxes.get(target);
    if (box) box.isFixed ??= getComputedStyle(target).position === "fixed";
  }
  for (const entry of entries) {
    const { target, isIntersecting, boundingClientRect: rect, rootBounds: view } = entry;
    const box = boxes.get(target);
    if (!box) {
      observer?.unobserve(target);
      continue;
    }
    box.listeners.forEach((moved, tell) => {
      if (moved.isConnected) return tell(entry);
      box.listeners.delete(tell);
      cssLoops.delete(moved);
      smilLoops.delete(moved);
    });
    if (!page) measure([target]);
    // Without this (in someone else's frame) a box just stays observed.
    if (!page || !view) continue;
    // One that's level with the viewport but hidden, or off to the side, can
    // come out without any scrolling, so it's the only kind that stays observed.
    // (For display: none, both the box and the view are all zeroes.)
    const isHidden = !isIntersecting && rect.top <= view.bottom && rect.bottom >= view.top;
    box.at = -page.boundingClientRect.top;
    box.turns = isHidden ? [] : [box.at + rect.top - view.bottom, box.at + rect.bottom - view.top];
    if (!isHidden || !boxes.has(target)) observer?.unobserve(target);
  }
  if (!page) return;
  isMeasuring = false;
  if (due.size) queueMicrotask(observeDue);
  if (hasScrolled) measurePassed();
  hasScrolled = false;
}

function forget(el: Element) {
  boxes.get(el)?.listeners.forEach((moved) => {
    cssLoops.delete(moved);
    smilLoops.delete(moved);
  });
  boxes.delete(el);
}

/** The whole drawing an SVG element is in, or the element itself. */
function whole(el: Element): Element {
  let top = el;
  while (top instanceof SVGElement && top.ownerSVGElement) top = top.ownerSVGElement;
  return top;
}

/**
 * What `el` is a part of. The loops of one scene rest and go on together, so
 * they stay in step: put `data-scene` on whatever else holds loops that keep
 * time with each other. An element on its own that slides out behind its
 * parent's edge can't tell when it's due back, so its parent stands in for it,
 * unless only its ::before or ::after moves.
 */
function sceneOf(el: Element, isStill = false): Element {
  const top = whole(el);
  if (top !== el) return top;
  return el.closest("figure, ol, ul, [data-scene]") ?? (isStill ? el : (el.parentElement ?? el));
}

/** Whether `inner` reaches so little outside `outer` that when it's in view, `outer` is near. */
function isWithin(inner: DOMRectReadOnly, outer: DOMRectReadOnly): boolean {
  const spare = MARGIN / 2;
  return (
    outer.width > 0 &&
    inner.top >= outer.top - spare &&
    inner.bottom <= outer.bottom + spare &&
    inner.left >= outer.left - spare &&
    inner.right <= outer.right + spare
  );
}

/** Calls back with whether `el` or its scene is near the viewport, now and whenever that changes. */
function watch(el: Element, scene: Element, onChange: (near: boolean) => void) {
  const own = whole(el);
  const last = new Map<Element, IntersectionObserverEntry>();
  const listener: Listener = (entry) => {
    last.set(entry.target, entry);
    onChange([...last.values()].some((box) => box.isIntersecting));
    // The scene is enough for an element that keeps within it.
    const [inner, outer] = [last.get(own), last.get(scene)];
    if (own === scene || boxes.get(own)?.isFixed || !inner || inner.time !== outer?.time) return;
    if (!isWithin(inner.boundingClientRect, outer.boundingClientRect)) return;
    last.delete(own);
    const box = boxes.get(own);
    box?.listeners.delete(listener);
    if (box?.listeners.size) return;
    boxes.delete(own);
    observer?.unobserve(own);
  };
  for (const part of new Set([scene, own])) {
    const box = boxes.get(part) ?? { listeners: new Map<Listener, Element>(), at: 0, turns: [] };
    box.listeners.set(listener, el);
    boxes.set(part, box);
  }
  measure([scene, own]);
}

/**
 * Rests every endless CSS animation in `root`, including any still waiting out
 * its delay: stopped one by one as they started, staggered ones would bunch up.
 * See [data-resting] in globals.css, which covers ::before and ::after as well.
 */
function restCss(root: Element) {
  for (const animation of root.getAnimations({ subtree: true })) {
    const { effect } = animation;
    if (!(animation instanceof CSSAnimation) || !(effect instanceof KeyframeEffect)) continue;
    const el = effect.target;
    if (!el || effect.getTiming().iterations !== Infinity || cssLoops.has(el)) continue;
    cssLoops.add(el);
    watch(el, sceneOf(el, !!effect.pseudoElement), (near) => el.toggleAttribute("data-resting", !near));
  }
}

function restSmil(loop: Element) {
  const svg = whole(loop);
  if (!(svg instanceof SVGSVGElement) || smilLoops.has(svg)) return;
  smilLoops.add(svg);
  watch(svg, svg, (near) => (near ? svg.unpauseAnimations() : svg.pauseAnimations()));
}

/** Rests the page's CSS and SVG loops, those already running and any that start later. */
export function restOffscreenLoops() {
  if (typeof IntersectionObserver === "undefined") return;
  if (process.env.NODE_ENV === "production") return start();

  // In development React compares attributes with the server's as it hydrates,
  // and would report [data-resting] on the parts it gets to last.
  let stop: VoidFunction | undefined;
  const timer = setTimeout(() => {
    stop = start();
  }, 3000);
  return () => {
    clearTimeout(timer);
    stop?.();
  };
}

function start() {
  const onCss = ({ target, pseudoElement }: AnimationEvent) => {
    if (!(target instanceof Element) || cssLoops.has(target)) return;
    const style = getComputedStyle(target, pseudoElement || null);
    if (style.animationIterationCount.includes("infinite")) restCss(sceneOf(target));
  };
  const onSmil = ({ target }: Event) => {
    if (target instanceof Element && target.getAttribute("repeatCount") === "indefinite") restSmil(target);
  };
  document.addEventListener("animationstart", onCss);
  // This one doesn't bubble.
  document.addEventListener("beginEvent", onSmil, true);

  restCss(document.documentElement);
  document.querySelectorAll('[repeatCount="indefinite"]').forEach(restSmil);

  return () => {
    document.removeEventListener("animationstart", onCss);
    document.removeEventListener("beginEvent", onSmil, true);
  };
}

function isEndless(transition: unknown): boolean {
  if (!transition || typeof transition !== "object") return false;
  if ("repeat" in transition && transition.repeat === Infinity) return true;
  return Object.values(transition).some((own) => own?.repeat === Infinity);
}

class RestFeature extends Feature<Element> {
  private near = true;
  private stop?: VoidFunction;

  mount() {
    const el = this.node.current;
    if (!el || typeof IntersectionObserver === "undefined") return;
    watch(el, sceneOf(el), (near) => {
      if (near === this.near) return;
      this.near = near;
      this.settle();
    });
    // This comes just before the animations are made.
    this.stop = this.node.on("AnimationStart", () => {
      if (!this.near) queueMicrotask(this.settle);
    });
  }

  unmount() {
    this.stop?.();
  }

  private settle = () => {
    for (const { animation } of this.node.values.values()) {
      const loop = animation instanceof AsyncMotionValueAnimation ? animation.animation : animation;
      if (!(loop instanceof JSAnimation || loop instanceof NativeAnimation)) continue;
      const { options } = loop as unknown as { options?: { repeat?: number } };
      if (options?.repeat !== Infinity) continue;
      if (this.near) {
        loop.play();
        continue;
      }
      loop.pause();
      // A loop that runs in script goes on asking for every frame while it's
      // paused, so its clock has to stop too. Playing starts it again.
      if (loop instanceof JSAnimation && !("stopJS" in loop)) {
        loop.tick(performance.now());
        loop["driver"]?.stop();
      }
    }
  };
}

/** For LazyMotion: rests framer-motion's endless loops. */
export const restOffscreen = {
  isEnabled: ({ transition, animate }: MotionNodeOptions) =>
    isEndless(transition) || isEndless((animate as { transition?: unknown } | undefined)?.transition),
  Feature: RestFeature,
};
