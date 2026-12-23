"use client";

import { type PointerEvent, type RefObject, useEffect, useState } from "react";
import { useReducedMotion } from "./useReducedMotion";

/**
 * Moves something on by itself, one turn at a time: only while `stage` is on
 * screen, never under the mouse, never for someone who's asked for less motion,
 * and never again once they've moved it themselves.
 */
export function useTour(stage: RefObject<HTMLElement | null>, { every, paused }: { every: number; paused: boolean }) {
  const [turn, setTurn] = useState(0);
  const [byItself, setByItself] = useState(true);
  const [held, setHeld] = useState(false);
  const [seen, setSeen] = useState(false);
  const calm = useReducedMotion();
  const running = byItself && seen && !held && !paused && !calm;

  useEffect(() => {
    if (!stage.current) return;
    const observer = new IntersectionObserver(([{ isIntersecting }]) => setSeen(isIntersecting));
    observer.observe(stage.current);
    return () => observer.disconnect();
  }, [stage]);

  useEffect(() => {
    if (!running) return;
    const timer = setTimeout(() => setTurn(turn + 1), every);
    return () => clearTimeout(timer);
  }, [running, turn, every]);

  return {
    turn,
    goTo: (next: number) => {
      setByItself(false);
      setTurn(next);
    },
    /** Goes on the stage, or whatever part of it should stop the tour while the mouse is there. */
    hold: {
      onPointerEnter: (event: PointerEvent) => event.pointerType === "mouse" && setHeld(true),
      onPointerLeave: () => setHeld(false),
    },
  };
}
