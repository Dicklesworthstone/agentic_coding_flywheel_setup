import { ArrowRight } from "lucide-react";
import Link from "next/link";
import { COMPLETE_GUIDE_PROMPT_COUNT } from "@/lib/complete-guide";
import {
  COMPLETE_GUIDE_EXHIBIT_COUNT,
  COMPLETE_GUIDE_OUTLINE,
  CORE_FLYWHEEL_EXHIBIT_COUNT,
  CORE_FLYWHEEL_OUTLINE,
  CORE_FLYWHEEL_PROMPT_COUNT,
  type GuidePart,
  guidePartCount,
} from "@/lib/guide-outlines";

// The two long-form guides on the landing page, shown by their tables of
// contents. They use the landing page's own type and theme tokens, not the
// guides' editorial look. Every count and chapter comes from the guide
// outlines (lib/guide-outlines.ts), which tests pin to the pages.

interface GuideCover {
  href: string;
  title: string;
  dek: string;
  outline: readonly GuidePart[];
  facts: string;
  cta: string;
}

const GUIDES: GuideCover[] = [
  {
    href: "/core-flywheel",
    title: "The Core Flywheel",
    dek: "Start here. The three tools that carry most of the method (Agent Mail, beads and bv), explained from scratch and followed through a worked example.",
    outline: CORE_FLYWHEEL_OUTLINE,
    facts: `${guidePartCount(CORE_FLYWHEEL_OUTLINE)} parts, ${CORE_FLYWHEEL_EXHIBIT_COUNT} exhibits, ${CORE_FLYWHEEL_PROMPT_COUNT} prompts`,
    cta: "Start with the core loop",
  },
  {
    href: "/complete-guide",
    title: "The Agentic Coding Flywheel",
    dek: "The whole method: refining a markdown plan across several models, turning it into beads, running a coordinated agent swarm, and reviewing and hardening what it builds.",
    outline: COMPLETE_GUIDE_OUTLINE,
    facts: `${guidePartCount(COMPLETE_GUIDE_OUTLINE)} parts, ${COMPLETE_GUIDE_EXHIBIT_COUNT} exhibits, ${COMPLETE_GUIDE_PROMPT_COUNT} prompts`,
    cta: "Read the complete guide",
  },
];

export function GuideCovers() {
  return (
    <ul role="list" className="grid gap-5 lg:grid-cols-2">
      {GUIDES.map((guide) => (
        <li key={guide.href} className="flex">
          <GuideCoverLink guide={guide} />
        </li>
      ))}
    </ul>
  );
}

function GuideCoverLink({ guide }: { guide: GuideCover }) {
  const titleId = `guide-cover${guide.href.replace("/", "-")}`;
  return (
    <Link
      href={guide.href}
      aria-labelledby={titleId}
      aria-describedby={`${titleId}-dek`}
      className="group flex w-full flex-col rounded-xl border border-border bg-card p-6 transition-colors hover:border-primary/60 focus-visible:outline-2 focus-visible:outline-offset-2 focus-visible:outline-primary sm:p-8"
    >
      <h3 id={titleId} className="font-mono text-xl font-bold tracking-tight">
        {guide.title}
      </h3>
      <p id={`${titleId}-dek`} className="mt-3 leading-relaxed text-muted-foreground">
        {guide.dek}
      </p>

      {/* The chapters say more about a guide than any badge could. Phones get
          the first few and the count; the page itself has the rest. */}
      <ol className="mt-6 grid gap-x-8 border-t border-border pt-5 text-sm sm:grid-cols-2">
        {guide.outline
          .filter((part) => part.number)
          .map((part, i) => (
            <li
              key={part.id}
              className={`grid grid-cols-[1.75rem_minmax(0,1fr)] py-1 ${i > 4 ? "max-sm:hidden" : ""}`}
            >
              <span aria-hidden="true" className="font-mono text-muted-foreground">
                {part.number}
              </span>
              {part.label}
            </li>
          ))}
      </ol>

      <span className="mt-auto flex flex-wrap items-baseline justify-between gap-x-6 gap-y-2 pt-7">
        <span className="inline-flex items-center gap-2 font-semibold text-primary">
          {guide.cta}
          <ArrowRight
            aria-hidden="true"
            className="size-4 transition-transform group-hover:translate-x-1"
          />
        </span>
        <span className="text-sm text-muted-foreground">{guide.facts}</span>
      </span>
    </Link>
  );
}
