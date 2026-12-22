import { getLessonBySlug } from "@/lib/lessons";
import { getManifestTldr, getManifestTool, manifestTldrTools } from "@/lib/manifest-adapter";
import { type TldrFlywheelTool, tldrFlywheelTools } from "@/lib/tldr-content";

/** What one entry of the catalog needs, and nothing it does not draw. */
export interface CatalogTool
  extends Pick<
    TldrFlywheelTool,
    | "id"
    | "name"
    | "shortName"
    | "href"
    | "category"
    | "stars"
    | "cliName"
    | "commandExample"
    | "whatItDoes"
    | "whyItsUseful"
    | "synergies"
    | "techStack"
    | "keyFeatures"
  > {
  /** The one-line answer to "what is it for". */
  purpose: string;
  language?: string;
  lessonHref?: string;
}

// Lessons are filed under the tool's own id. These are the ones that are not.
const LESSON_SLUGS: Record<string, string> = {
  acfs: "acfs-doctor",
  br: "beads",
  mail: "agent-mail",
  ntm: "ntm-core",
  rust_proxy: "rust-proxy",
  slb: "safety-tools",
};

function firstSentence(text: string): string {
  return text.match(/^.*?[.!?](?=\s|$)/)?.[0] ?? text;
}

function toCatalogTool(tool: TldrFlywheelTool): CatalogTool {
  // Tools appended straight from the manifest carry its id, not a short one.
  const generated =
    getManifestTldr(tool.id) ?? manifestTldrTools.find((entry) => entry.id === tool.id);
  // Looked up, not assumed: a tool without a lesson gets no link, never a 404.
  const lesson = getLessonBySlug(LESSON_SLUGS[tool.id] ?? tool.id);

  return {
    id: tool.id,
    name: tool.name,
    shortName: tool.shortName,
    href: tool.href,
    category: tool.category,
    stars: tool.stars,
    cliName: tool.cliName,
    commandExample: tool.commandExample,
    whatItDoes: tool.whatItDoes,
    whyItsUseful: tool.whyItsUseful,
    synergies: tool.synergies,
    techStack: tool.techStack,
    keyFeatures: tool.keyFeatures,
    purpose: generated?.tagline || firstSentence(tool.whatItDoes),
    language: getManifestTool(tool.id)?.language ?? tool.techStack[0],
    lessonHref: lesson && `/learn/${lesson.slug}`,
  };
}

/**
 * Runs on the server, so the catalog's 2,000-line source and the manifest stay
 * out of the browser's bundle.
 */
export const catalogTools: CatalogTool[] = tldrFlywheelTools.map(toCatalogTool);
