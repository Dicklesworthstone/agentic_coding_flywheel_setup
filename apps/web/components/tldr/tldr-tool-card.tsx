"use client";

import { Check, ChevronDown, Copy, ExternalLink, Star } from "lucide-react";
import Link from "next/link";
import { useRef } from "react";
import type { CatalogTool } from "@/components/tldr/catalog";
import { belowFilterBar, Highlight } from "@/components/tldr/filter-bar";
import { formatStarCount, formatStarCountFull } from "@/lib/format-stars";
import {
  COPY_FAILURE_MESSAGE,
  COPY_SUCCESS_MESSAGE,
  useCopyFeedback,
} from "@/lib/hooks/useCopyFeedback";
import { cn } from "@/lib/utils";

interface TldrToolCardProps {
  tool: CatalogTool;
  /** The whole catalog, to name the tools this one works with. */
  allTools: readonly CatalogTool[];
  /** The current search, to mark what matched. */
  query?: string;
  /** Where the search matched when that is not already on the row. */
  matchedText?: string;
}

// Quieter than the site's teal links on purpose: there are eighty of these.
const linkClass =
  "inline-flex min-h-11 items-center gap-1.5 rounded-sm text-foreground underline decoration-border underline-offset-4 transition-colors hover:decoration-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:min-h-8";

/**
 * One representative command (from the manifest). The README calls this a
 * copyable example, so it has a real copy button: the confirmation only appears
 * after the clipboard write resolves, and a failure shows a visible instruction
 * instead of nothing.
 */
function ExampleCommand({ command, toolName }: { command: string; toolName: string }) {
  const codeRef = useRef<HTMLElement>(null);
  const { state, copied, failed, copy } = useCopyFeedback();

  return (
    <div>
      <div className="flex items-stretch overflow-hidden rounded-lg border border-border bg-card font-mono text-[0.8125rem]">
        <div
          className="scrollbar-hide min-w-0 flex-1 overflow-x-auto py-3 pl-4 pr-3 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
          tabIndex={0}
          role="region"
          aria-label={`${toolName} example command`}
        >
          <span className="whitespace-nowrap">
            <span className="select-none text-green" aria-hidden="true">
              ${" "}
            </span>
            <code ref={codeRef}>{command}</code>
          </span>
        </div>
        <button
          type="button"
          onClick={() => void copy(command, { selectOnFailure: codeRef.current })}
          aria-label={copied ? "Copied" : `Copy ${toolName} example command`}
          className="inline-flex min-h-11 w-12 shrink-0 items-center justify-center border-l border-border text-muted-foreground transition-colors hover:bg-muted hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
        >
          {copied ? (
            <Check className="size-4 text-green" aria-hidden="true" />
          ) : (
            <Copy className="size-4" aria-hidden="true" />
          )}
        </button>
      </div>
      <p
        role="status"
        aria-live="polite"
        className={cn("mt-1.5 text-sm", failed ? "text-amber" : "text-green", state === "idle" && "sr-only")}
      >
        {copied ? COPY_SUCCESS_MESSAGE : failed ? COPY_FAILURE_MESSAGE : ""}
      </p>
    </div>
  );
}

/**
 * One tool as a ruled row: the command you type, what it is called, what it is
 * for. The rest is a native <details>, so find-in-page and a page without
 * JavaScript still reach it.
 */
export function TldrToolCard({ tool, allTools, query = "", matchedText }: TldrToolCardProps) {
  const command = tool.cliName ?? tool.shortName;
  // The short name is usually the command in capitals, or part of the full
  // name. Show it only where it says something new (sysmoni is SRPS).
  const shortNameIsNews =
    tool.shortName.toLowerCase() !== command.toLowerCase() &&
    !tool.name.toLowerCase().includes(tool.shortName.toLowerCase());
  const onGitHub = tool.href.startsWith("https://github.com/");
  const partners = tool.synergies.flatMap((synergy) => {
    const partner = allTools.find((other) => other.id === synergy.toolId);
    return partner ? [{ ...synergy, partner }] : [];
  });

  return (
    <li
      id={tool.id}
      data-testid="tool-card"
      className={cn("group/tool relative border-b border-border", belowFilterBar)}
    >
      <details className="group/details">
        <summary className="grid cursor-pointer list-none grid-cols-[minmax(0,1fr)_1.25rem] items-start gap-x-4 rounded-sm py-3 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring sm:grid-cols-[5.5rem_minmax(0,1fr)_1.25rem] sm:pb-1.5 sm:pt-4 md:max-lg:pb-4 [&::-webkit-details-marker]:hidden">
          {/* On a phone the command runs into the name on one line; from sm up
              this wrapper dissolves and the two become columns of the grid. */}
          <div className="min-w-0 leading-snug sm:contents">
            {tool.cliName ? (
              <code className="mr-1.5 font-mono text-[0.9375rem] font-bold text-foreground sm:mr-0 sm:text-sm sm:leading-6">
                <Highlight text={command} query={query} />
              </code>
            ) : (
              <span className="mr-1.5 font-mono text-[0.9375rem] font-bold text-foreground sm:mr-0 sm:text-sm sm:leading-6">
                <Highlight text={command} query={query} />
              </span>
            )}
            <div className="inline min-w-0 sm:block">
              <h3 className="inline font-medium text-foreground sm:block sm:leading-6">
                <Highlight text={tool.name} query={query} />
                {shortNameIsNews && (
                  <span className="ml-2 font-mono text-sm font-normal text-muted-foreground">
                    <Highlight text={tool.shortName} query={query} />
                  </span>
                )}
              </h3>
              <p className="mt-0.5 text-sm leading-relaxed text-muted-foreground">
                <Highlight text={tool.purpose} query={query} />
              </p>
              {matchedText && (
                <p className="mt-1.5 text-sm leading-relaxed text-foreground">
                  <Highlight text={matchedText} query={query} />
                </p>
              )}
            </div>
          </div>
          <ChevronDown
            className="mt-0.5 size-5 text-muted-foreground transition-transform group-open/details:rotate-180"
            aria-hidden="true"
          />
        </summary>

        <div className="space-y-4 pb-3 pt-2 text-[0.9375rem] leading-relaxed sm:pl-[6.5rem]">
          <p>{tool.whatItDoes}</p>
          {/* Manifest-only entries have nothing here beyond their one-liner. */}
          {tool.whyItsUseful !== tool.purpose && (
            <p className="text-muted-foreground">{tool.whyItsUseful}</p>
          )}

          {tool.commandExample && (
            <ExampleCommand command={tool.commandExample} toolName={tool.name} />
          )}

          {tool.keyFeatures.length > 0 && (
            <div>
              <h4 className="text-sm font-semibold">Features</h4>
              <ul className="mt-1.5 list-disc space-y-1 pl-4 text-muted-foreground marker:text-border">
                {tool.keyFeatures.map((feature) => (
                  <li key={feature}>{feature}</li>
                ))}
              </ul>
            </div>
          )}

          {partners.length > 0 && (
            <div>
              <h4 className="text-sm font-semibold">Works with</h4>
              <ul className="mt-1.5 space-y-1.5 text-muted-foreground">
                {partners.map(({ toolId, description, partner }) => (
                  <li key={toolId}>
                    <a
                      href={`#${toolId}`}
                      className="rounded-sm font-medium text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                    >
                      {partner.name}
                    </a>
                    : {description}
                  </li>
                ))}
              </ul>
            </div>
          )}

          {tool.techStack.length > 0 && (
            <p className="text-sm text-muted-foreground">
              <span className="font-semibold text-foreground">Built with</span>{" "}
              {tool.techStack.join(", ")}
            </p>
          )}
        </div>
      </details>

      {/* Outside the summary, because a link inside a disclosure button is not
          reachable. On a phone it waits until the entry is open; on a tablet,
          where the list is one wide column, it sits at the end of the row. */}
      <div className="hidden flex-wrap items-center gap-x-4 pb-2 text-sm text-muted-foreground group-has-[[open]]/tool:flex sm:flex sm:pb-2.5 sm:pl-[6.5rem] md:max-lg:absolute md:max-lg:right-9 md:max-lg:top-3 md:max-lg:p-0">
        {tool.language && <span>{tool.language}</span>}
        {tool.stars !== undefined && tool.stars > 0 && (
          <span
            className="inline-flex items-center gap-1 tabular-nums"
            title={`${formatStarCountFull(tool.stars)} stars`}
          >
            <Star className="size-3.5" aria-hidden="true" />
            {formatStarCount(tool.stars)}
            <span className="sr-only"> GitHub stars</span>
          </span>
        )}
        <a
          href={tool.href}
          target="_blank"
          rel="noopener noreferrer"
          aria-label={onGitHub ? `View ${tool.name} on GitHub` : `${tool.name} website`}
          className={linkClass}
        >
          {onGitHub ? "GitHub" : "Website"}
          <ExternalLink className="size-3.5" aria-hidden="true" />
        </a>
        {tool.lessonHref && (
          <Link href={tool.lessonHref} aria-label={`Lesson on ${tool.name}`} className={linkClass}>
            Lesson
          </Link>
        )}
      </div>
    </li>
  );
}

export default TldrToolCard;
