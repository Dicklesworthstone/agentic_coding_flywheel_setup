/**
 * The parts of the two long-form guides, in reading order.
 *
 * One list per guide drives each guide's section headings, its navigation
 * (sidebar, phone rail and contents sheet), the skyline of parts on its cover,
 * and the guide cards on the landing page.
 * lib/complete-guide.test.ts checks every list against the page that renders
 * it, along with the prompt and exhibit counts below.
 */

export interface GuidePart {
  /** Fragment id of the part's <section>. */
  id: string;
  /** Part number ("1"…); empty for an unnumbered interlude. */
  number: string;
  /** Short label for navigation. */
  label: string;
  /** The part's heading. */
  title: string;
  /** The words of the heading that are in the part's colour. */
  lit: string;
  /** About how many words the part has: how tall it stands in the skyline on the cover. */
  words: number;
}

export const COMPLETE_GUIDE_OUTLINE: readonly GuidePart[] = [
  { id: "workflow", number: "1", label: "Workflow", title: "The complete workflow", lit: "workflow", words: 880 },
  { id: "philosophy", number: "2", label: "Why plan first", title: "Why planning is 90% of the work", lit: "90% of the work", words: 1590 },
  { id: "planning", number: "3", label: "The plan", title: "Creating & refining the markdown plan", lit: "markdown plan", words: 4780 },
  { id: "beads", number: "4", label: "Plan → beads", title: "Converting the plan into beads", lit: "into beads", words: 2280 },
  { id: "polishing", number: "5", label: "Polish beads", title: "Check your beads N times, implement once", lit: "implement once", words: 1430 },
  { id: "idea-wizard", number: "", label: "Existing projects", title: "Adding features to existing projects", lit: "existing projects", words: 3230 },
  { id: "coordination", number: "6", label: "Coordination", title: "The coordination stack", lit: "stack", words: 3330 },
  { id: "swarm", number: "7", label: "The swarm", title: "Launching & running the swarm", lit: "the swarm", words: 5060 },
  { id: "review", number: "8", label: "Review & harden", title: "Review, testing & hardening", lit: "hardening", words: 4700 },
  { id: "toolchain", number: "9", label: "Toolchain", title: "The complete toolchain", lit: "toolchain", words: 1960 },
  { id: "flywheel", number: "10", label: "Flywheel", title: "The flywheel effect", lit: "effect", words: 5690 },
];

export const CORE_FLYWHEEL_OUTLINE: readonly GuidePart[] = [
  { id: "why", number: "1", label: "Why start here", title: "Why a simpler starting point", lit: "starting point", words: 320 },
  { id: "terms", number: "2", label: "Five terms", title: "Five terms you need", lit: "you need", words: 240 },
  { id: "core-loop", number: "3", label: "The core loop", title: "The core loop", lit: "loop", words: 370 },
  { id: "three-tools", number: "4", label: "One machine", title: "The three tools are a single machine", lit: "a single machine", words: 520 },
  { id: "artifact-ladder", number: "5", label: "Artifact ladder", title: "The artifact ladder", lit: "ladder", words: 480 },
  { id: "example", number: "6", label: "Worked example", title: "A concrete example: Atlas Notes", lit: "Atlas Notes", words: 700 },
  { id: "operating-rhythm", number: "7", label: "Operating rhythm", title: "The operating rhythm", lit: "rhythm", words: 2230 },
  { id: "operator", number: "8", label: "The human’s job", title: "The human’s job", lit: "job", words: 1330 },
  { id: "failure-modes", number: "9", label: "Failure modes", title: "Common failure modes", lit: "failure modes", words: 470 },
  { id: "what-it-feels-like", number: "10", label: "When it clicks", title: "What it feels like once it clicks", lit: "once it clicks", words: 250 },
  { id: "helpers", number: "11", label: "Helper tools", title: "Helper utilities: DCG, UBS & CASS", lit: "DCG, UBS & CASS", words: 480 },
  { id: "getting-started", number: "12", label: "Getting started", title: "Getting started", lit: "started", words: 480 },
];

const WORDS_PER_MINUTE = 230;

/** Whole minutes it takes to read so many words, and never none. */
export function readingMinutes(words: number): number {
  return Math.max(1, Math.round(words / WORDS_PER_MINUTE));
}

/** "34 min", "2 h 32 min". */
export function formatMinutes(minutes: number): string {
  if (minutes < 60) return `${minutes} min`;
  const rest = minutes % 60;
  return `${Math.floor(minutes / 60)} h${rest ? ` ${rest} min` : ""}`;
}

/**
 * Stable, readable fragment ids for sub-headings ("planning-the-foundation-bundle")
 * and prompts ("prompt-" + slug of the title).
 */
export function guideSlug(text: string): string {
  return text
    .toLowerCase()
    .replace(/&/g, " and ")
    .replace(/['’]/g, "")
    .replace(/[^a-z0-9]+/g, "-")
    .replace(/^-+|-+$/g, "")
    .slice(0, 72)
    .replace(/-+$/, "");
}

/** Numbered parts only: an interlude is not a part. */
export function guidePartCount(outline: readonly GuidePart[]): number {
  return outline.filter((part) => part.number).length;
}

/** Interactive exhibits rendered on each page (checked against the page source). */
export const COMPLETE_GUIDE_EXHIBIT_COUNT = 11;
export const CORE_FLYWHEEL_EXHIBIT_COUNT = 7;

/** PromptBlock count on the core guide (the complete guide's lives in lib/complete-guide.ts). */
export const CORE_FLYWHEEL_PROMPT_COUNT = 7;

export const CORE_FLYWHEEL_REVIEWED_ON = "November 27, 2026";

export const GUIDE_SOURCE_BASE =
  "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/blob/main/apps/web/app";
export const GUIDE_ISSUES_URL =
  "https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues";
