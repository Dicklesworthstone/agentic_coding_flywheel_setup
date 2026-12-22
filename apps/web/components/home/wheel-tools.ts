/** The ten core tools, in rim order, with the colour each one keeps down the page. */
export const WHEEL_TOOLS = [
  { name: "NTM", hex: "#38bdf8" },
  { name: "Mail", hex: "#a78bfa" },
  { name: "DCG", hex: "#fb5c74" },
  { name: "UBS", hex: "#ff8a4c" },
  { name: "SLB", hex: "#facc15" },
  { name: "CASS", hex: "#22d3ee" },
  { name: "BV", hex: "#34d399" },
  { name: "CM", hex: "#f472d0" },
  { name: "CAAM", hex: "#fbbf24" },
  { name: "RU", hex: "#818cf8" },
] as const;

export type WheelToolName = (typeof WHEEL_TOOLS)[number]["name"];

export function toolHex(name: WheelToolName): string {
  return WHEEL_TOOLS.find((tool) => tool.name === name)?.hex ?? WHEEL_TOOLS[0].hex;
}
