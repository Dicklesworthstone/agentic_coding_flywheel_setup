/** The cloud on /cloud-agents, as both its drawing and its 3D version need it. The wheel's rim has a radius of 5. */

/** The heaps it's piled from: where each one is, y upwards, and its radius. */
export const PUFFS: readonly (readonly [number, number, number, number])[] = [
  [0.2, 1.1, -0.2, 2.35],
  [-2.3, 0.5, 0.3, 1.85],
  [2.6, 0.6, -0.1, 1.95],
  [-4.25, -0.25, 0, 1.25],
  [4.5, -0.2, 0.1, 1.2],
  [1.35, 2.5, -0.5, 1.45],
  [-1.2, 2.2, 0, 1.4],
  [0.4, -0.35, 1.5, 1.45],
  [-2.2, -0.45, 1.5, 1.1],
  [2.5, -0.5, 1.4, 1.15],
];
/** It's flat underneath, this far below the middle of the wheel. */
export const BASE = -1.35;
/** How far the wheel leans back, and how far to the side. */
export const TILT = -1.16;
export const ROLL = -0.13;
