import { notFound } from "next/navigation";
import { createSocialImage } from "@/lib/social-image";
import { toolSocialData } from "@/lib/social-image-routes";
import { getTool, TOOL_IDS } from "./tool-data";

// The card shows the tool's example command only when it is one short
// invocation; pipelines and long examples fall back to tags (toolSocialData).
export const alt =
  "Agent Flywheel tool deep dive card: the tool's name, what it does, and an example command";
export const size = { width: 1200, height: 630 };
export const contentType = "image/jpeg";
// Share card design 3: see SOCIAL_CARD_DESIGN in lib/social-image.tsx.

/** Renders every tool's card at build time, so a link preview never waits for one. */
export function generateStaticParams(): { tool: string }[] {
  return TOOL_IDS.map((tool) => ({ tool }));
}

export default async function Image({ params }: { params: Promise<{ tool: string }> }) {
  const { tool } = await params;
  const doc = getTool(tool);
  if (!doc) notFound();
  return createSocialImage(toolSocialData(doc), "opengraph");
}
