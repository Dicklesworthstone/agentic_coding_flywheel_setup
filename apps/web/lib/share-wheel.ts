/**
 * Where the flywheel sits on a share card, shared by the script that renders
 * the art (scripts/render-share-art.mjs, with three.js) and the card template
 * that draws labels, lamps and progress on top of it (lib/social-image.tsx,
 * with this file's arithmetic). Change the pose and both move together; then
 * run `bun run generate:share-art`.
 */

export const ART_WIDTH = 1200;
export const ART_HEIGHT = 630;

/** Radius of the rim in world units; the same as RIM in wheel-scene.ts. */
const RIM = 5;

export const SHARE_POSE = {
  /** Vertical field of view, in degrees. */
  fov: 38,
  /** The wheel's width in pixels, and where its hub sits on the card. */
  size: 900,
  x: 872,
  y: 322,
  tilt: -0.93,
  roll: -0.3,
} as const;

/** How far the rim has turned, in radians: it puts the home card's ten tools in place. */
export const SHARE_SPIN = 0.6;

/** World units per pixel at the wheel, and how far away the camera is. */
export const SHARE_UNIT = (RIM * 2) / SHARE_POSE.size;
export const SHARE_DISTANCE = (SHARE_UNIT * ART_HEIGHT) / (2 * Math.tan((SHARE_POSE.fov * Math.PI) / 360));

/**
 * The pixel under a point on the rim. `turn` goes from 0 to 1 counterclockwise
 * round the wheel, starting at its right-hand side.
 */
export function wheelPoint(turn: number): { x: number; y: number } {
  const angle = turn * Math.PI * 2;
  const x = Math.cos(angle) * RIM;
  const y = Math.sin(angle) * RIM;
  // Tilted back about the horizontal axis, then rolled in the plane of the card.
  const lifted = y * Math.cos(SHARE_POSE.tilt);
  const depth = y * Math.sin(SHARE_POSE.tilt);
  const worldX = x * Math.cos(SHARE_POSE.roll) - lifted * Math.sin(SHARE_POSE.roll);
  const worldY = x * Math.sin(SHARE_POSE.roll) + lifted * Math.cos(SHARE_POSE.roll);
  const cx = (SHARE_POSE.x - ART_WIDTH / 2) * SHARE_UNIT;
  const cy = (ART_HEIGHT / 2 - SHARE_POSE.y) * SHARE_UNIT;
  const scale = SHARE_DISTANCE / (SHARE_DISTANCE - depth) / SHARE_UNIT;
  return {
    x: ART_WIDTH / 2 + (cx + worldX) * scale,
    y: ART_HEIGHT / 2 - (cy + worldY) * scale,
  };
}

/** Five hues round the disc for each kind of page, as hex. */
export const SHARE_HUES = {
  /** The landing page's own spectrum. */
  default: ["#19dfe8", "#4d7dff", "#a05cff", "#ff57bd", "#ffb04a"],
  flywheel: ["#a05cff", "#ff57bd", "#c04dff", "#4d7dff", "#19dfe8"],
  guide: ["#ff7a1a", "#ffb04a", "#ff4d3d", "#ff57a0", "#ff8a1f"],
  learn: ["#19e6d0", "#19b4ff", "#34e0a1", "#19dfe8", "#4d9dff"],
  wizard: ["#ffb04a", "#ff8a3d", "#ff57bd", "#ffd166", "#ff6b4a"],
  tools: ["#38bdf8", "#4d7dff", "#8b6bff", "#22d3ee", "#5c88ff"],
  workflow: ["#34e0a1", "#19dfe8", "#a3e635", "#2dd4bf", "#4ade80"],
  security: ["#ff4d6d", "#ff57bd", "#ff7a59", "#e11d72", "#ff8fa3"],
  support: ["#818cf8", "#a05cff", "#4d9dff", "#c084fc", "#6f7bff"],
  /** Tokyo Night, like the /omarchy page. */
  omarchy: ["#7dcfff", "#9ece6a", "#7aa2f7", "#bb9af7", "#73daca"],
} as const satisfies Record<string, readonly [string, string, string, string, string]>;

export type ShareTheme = keyof typeof SHARE_HUES;
