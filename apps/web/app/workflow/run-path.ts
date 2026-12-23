/**
 * The shape of the run on /workflow. One track splits into four plans, they
 * come back together, the result is cut into beads for eight agents, and it's
 * all joined up again at the end. `u` is how far along you are, counted in
 * stages: the middle of the first is 0.5, and of the last 4.5.
 */

export const STAGES = 5;
export const PLANS = 4;
export const AGENTS = 8;

export const SPLIT = 0.08;
export const MERGE = 0.98;
export const CUT = 1.4;
export const JOIN = 4.34;
/** Where the hoops stand that every bead is checked in. */
export const HOOPS = [3.3, 3.72] as const;

const TAU = Math.PI * 2;

/** 0 before `from`, 1 after `to`, and a smooth climb between them. */
export function ramp(from: number, to: number, u: number): number {
  const t = Math.min(Math.max((u - from) / (to - from), 0), 1);
  return t * t * (3 - 2 * t);
}

export type Track = "plan" | "agent";

/** How far the tracks stand from the middle of the run. */
export function spread(track: Track, u: number): number {
  return track === "plan"
    ? 0.95 * ramp(SPLIT, 0.45, u) * (1 - ramp(0.58, MERGE, u))
    : (1.5 - 0.45 * ramp(2.75, 3.2, u)) * ramp(CUT, 2.1, u) * (1 - ramp(3.76, JOIN, u));
}

/** The middle of the run at `u`, which sways a little from side to side. */
export function middle(u: number): number {
  return 0.22 * Math.sin(u * 1.35 + 0.5);
}

/** Where a track is at `u`: across the run, and towards you. */
export function place(track: Track, lane: number, u: number): [across: number, depth: number] {
  const turn = track === "plan" ? lane / PLANS + (u - 0.3) * 0.5 : lane / AGENTS + (u - CUT) * 0.36;
  const out = spread(track, u);
  return [middle(u) + out * Math.cos(turn * TAU), out * Math.sin(turn * TAU)];
}
