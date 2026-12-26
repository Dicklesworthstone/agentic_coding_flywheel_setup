"use client";

import { Pause, Play } from "lucide-react";
import { type CSSProperties, type ReactNode, type RefObject, useCallback, useEffect, useRef, useState, useSyncExternalStore } from "react";
import { useInView } from "@/components/motion";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn, isInteractiveKeyboardTarget, spectrumRgb } from "@/lib/utils";
import styles from "./exhibit.module.css";

/** Lights everything inside an element in the colour at this place on the spectrum, from 0 to 1. */
export const lit = (position: number) => ({ "--c": spectrumRgb(position) }) as CSSProperties;

export const vars = (values: Record<`--${string}`, string | number>) => values as CSSProperties;

/** Written the way a browser writes it, so the server's page and the client's agree. */
export const round = (value: number, places = 2) => Number(value.toFixed(places));

/** What went wrong is always this colour, whatever the part's own is. */
export const WRONG = "255, 92, 134";

interface ExhibitProps {
  ref?: RefObject<HTMLDivElement | null>;
  title: string;
  /** What to look at, or what to try. */
  intro?: ReactNode;
  /** Buttons that belong to the whole exhibit. */
  controls?: ReactNode;
  className?: string;
  /** Makes it a region of the page with this name. */
  label?: string;
  children: ReactNode;
}

/** An interactive figure of a guide: no box, only its own light. */
export function Exhibit({ ref, title, intro, controls, className, label, children }: ExhibitProps) {
  return (
    <div
      ref={ref}
      data-exhibit=""
      role={label ? "region" : undefined}
      aria-label={label}
      className={cn(styles.exhibit, "group/viz", className)}
    >
      <header className={styles.head}>
        <div>
          <h3>{title}</h3>
          {intro && <p>{intro}</p>}
        </div>
        {controls && <div className={styles.controls}>{controls}</div>}
      </header>
      {children}
    </div>
  );
}

function onTabChange(callback: () => void) {
  document.addEventListener("visibilitychange", callback);
  return () => document.removeEventListener("visibilitychange", callback);
}

/** Whether the page's tab is the one in front. In a hidden one nothing scrolls, so what's in view never changes. */
export const useTabInFront = () => useSyncExternalStore(onTabChange, () => !document.hidden, () => true);

interface StepsOptions {
  count: number;
  /** How long auto-play stays on a step. Without it there's nothing to play. */
  every?: number;
  /** Whether it plays before anyone asks it to. */
  autoPlay?: boolean;
  /** The step that follows the last one, or null if it ends there. */
  after?: number | null;
}

/**
 * A figure with steps. The left and right arrow keys go through them while it's
 * in the middle of the screen or one of its buttons has the focus, and nothing
 * else is taken from the page. Auto-play rests out of sight, ends as soon as
 * someone picks a step, and doesn't exist with reduced motion.
 */
export function useSteps({ count, every, autoPlay = false, after = 0 }: StepsOptions) {
  const ref = useRef<HTMLDivElement>(null);
  const wasSeen = useInView(ref, { once: true, margin: "-80px" });
  const isInFront = useTabInFront();
  const isNear = useInView(ref, { margin: "150px" }) && isInFront;
  const isStill = useReducedMotion();
  const [step, setStep] = useState(0);
  const [isPlaying, setIsPlaying] = useState(autoPlay);

  useEffect(() => {
    if (!every || !isPlaying || !wasSeen || !isNear || isStill) return;
    const timer = window.setTimeout(() => {
      const next = step + 1 < count ? step + 1 : (after ?? step);
      setStep(next);
      if (after === null && next === count - 1) setIsPlaying(false);
    }, every);
    return () => window.clearTimeout(timer);
  }, [after, count, every, isPlaying, isNear, isStill, step, wasSeen]);

  const pick = useCallback((to: number) => {
    setStep(to);
    setIsPlaying(false);
  }, []);

  /** Plays it from the first step. With reduced motion there's only the outcome to show. */
  const start = useCallback(() => {
    setStep(isStill ? count - 1 : 0);
    setIsPlaying(!isStill);
  }, [count, isStill]);

  useEffect(() => {
    if (!wasSeen) return;
    const onKeyDown = (event: KeyboardEvent) => {
      const isForward = event.key === "ArrowRight";
      if (!ref.current || (!isForward && event.key !== "ArrowLeft")) return;
      if (event.defaultPrevented || event.isComposing || event.ctrlKey || event.metaKey || event.altKey) return;
      if (!(event.target instanceof HTMLButtonElement && ref.current.contains(event.target))) {
        const { top, bottom } = ref.current.getBoundingClientRect();
        const middle = window.innerHeight / 2;
        if (isInteractiveKeyboardTarget(event.target) || top > middle || bottom < middle) return;
      }
      event.preventDefault();
      setIsPlaying(false);
      setStep((at) => {
        if (isForward) return at + 1 < count ? at + 1 : (after ?? at);
        return at > 0 ? at - 1 : after === 0 ? count - 1 : 0;
      });
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, [after, count, wasSeen]);

  return { ref, step, pick, start, isPlaying, setIsPlaying, isStill, wasSeen, isNear };
}

/** Its name stays the same and aria-pressed says whether it's on; the picture says so to everyone else. */
export function AutoToggle({ name, steps }: { name: "Auto-Tour" | "Auto-Play"; steps: Pick<ReturnType<typeof useSteps>, "isPlaying" | "setIsPlaying" | "isStill"> }) {
  if (steps.isStill) return null;
  const Icon = steps.isPlaying ? Pause : Play;
  return (
    <button type="button" aria-pressed={steps.isPlaying} onClick={() => steps.setIsPlaying((on) => !on)} className={styles.toggle}>
      <Icon aria-hidden="true" />
      {name}
    </button>
  );
}

interface ActionProps {
  icon?: typeof Play;
  children: ReactNode;
  onClick: () => void;
  disabled?: boolean;
  "aria-label"?: string;
}

/**
 * A button of an exhibit that does something once. It's never really disabled,
 * because many have nothing left to do once they're pressed, and a disabled
 * button loses the focus.
 */
export function Action({ icon: Icon, children, onClick, disabled, ...rest }: ActionProps) {
  return (
    <button type="button" className={styles.toggle} aria-disabled={disabled || undefined} onClick={disabled ? undefined : onClick} {...rest}>
      {Icon && <Icon aria-hidden="true" />}
      {children}
    </button>
  );
}

interface ChoicesProps {
  /** What is being chosen. */
  label: string;
  options: readonly { name: string; rgb?: string }[];
  chosen: number;
  onChoose: (index: number) => void;
  className?: string;
}

/** A few options of which exactly one is on. */
export function Choices({ label, options, chosen, onChoose, className }: ChoicesProps) {
  return (
    <div role="group" aria-label={label} className={cn(styles.choices, className)}>
      {options.map((option, i) => (
        <button
          key={option.name}
          type="button"
          aria-pressed={i === chosen}
          onClick={() => onChoose(i)}
          style={option.rgb ? vars({ "--c": option.rgb }) : undefined}
        >
          {option.name}
        </button>
      ))}
    </div>
  );
}

interface ScrubberProps {
  label: string;
  /** The last position. The first is 0. */
  max: number;
  value: number;
  onChange: (value: number) => void;
  /** What this position is, in words. */
  says: string;
  step?: number;
}

/** Drags through a story. */
export function Scrubber({ label, max, value, onChange, says, step = 1 }: ScrubberProps) {
  return (
    <input
      type="range"
      aria-label={label}
      aria-valuetext={says}
      min={0}
      max={max}
      step={step}
      value={value}
      onChange={(event) => onChange(Number(event.target.value))}
      className={styles.scrubber}
      style={vars({ "--at": `${round((value / max) * 100)}%` })}
    />
  );
}

/**
 * Every version of a text in the same place, one of them showing. So the page
 * never moves when it changes, and all of it is there before any script is.
 */
export function Stack({ shown, className, children, live }: { shown: number; className?: string; children: ReactNode[]; live?: boolean }) {
  return (
    <div className={cn(styles.stack, className)} aria-live={live ? "polite" : undefined}>
      {children.map((child, i) => (
        <div key={i} data-shown={i === shown ? "" : undefined} aria-hidden={i === shown ? undefined : true}>
          {child}
        </div>
      ))}
    </div>
  );
}
