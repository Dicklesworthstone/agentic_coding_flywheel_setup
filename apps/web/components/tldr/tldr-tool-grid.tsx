"use client";

import { type ReactNode, useCallback, useEffect, useMemo, useRef, useState } from "react";
import type { CatalogTool } from "@/components/tldr/catalog";
import { FilterBar, NoMatches } from "@/components/tldr/filter-bar";
import { TldrToolCard } from "@/components/tldr/tldr-tool-card";
import { cn, isInteractiveKeyboardTarget } from "@/lib/utils";

interface TldrToolGridProps {
  tools: readonly CatalogTool[];
}

type CategoryFilter = "all" | CatalogTool["category"];

interface Match {
  tool: CatalogTool;
  /** The passage that matched, when it is not one the closed row already shows. */
  matchedText?: string;
}

/** The words around a match, cut at spaces, for a long description. */
function excerpt(text: string, needle: string): string {
  if (text.length <= 90) return text;
  const at = text.toLowerCase().indexOf(needle);
  const start = at < 40 ? 0 : text.indexOf(" ", at - 40) + 1;
  const wanted = at + needle.length + 50;
  const end = wanted >= text.length ? text.length : text.lastIndexOf(" ", wanted);
  // A needle longer than the window would otherwise be cut in half.
  const safeEnd = Math.max(end, at + needle.length);
  return `${start > 0 ? "…" : ""}${text.slice(start, safeEnd)}${safeEnd < text.length ? "…" : ""}`;
}

function matchTools(tools: readonly CatalogTool[], query: string): Match[] {
  const needle = query.toLowerCase().trim();
  if (!needle) return tools.map((tool) => ({ tool }));

  const found = tools.flatMap<Match>((tool) => {
    const matches = (text: string) => text.toLowerCase().includes(needle);
    if ([tool.name, tool.shortName, tool.cliName ?? "", tool.purpose].some(matches)) {
      return [{ tool }];
    }
    const hidden = [
      tool.commandExample ?? "",
      ...tool.keyFeatures,
      tool.whatItDoes,
      tool.whyItsUseful,
      `Built with ${tool.techStack.join(", ")}`,
    ].find(matches);
    return hidden === undefined ? [] : [{ tool, matchedText: excerpt(hidden, needle) }];
  });
  // A tool called "Session Search" is a better answer to "search" than one
  // that mentions searching somewhere in its description.
  return [
    ...found.filter(({ matchedText }) => matchedText === undefined),
    ...found.filter(({ matchedText }) => matchedText !== undefined),
  ];
}

/**
 * Two lists side by side rather than one grid: opening an entry then pushes
 * down its own column only, instead of leaving a hole beside it. They read
 * down the left column first, which is also the order on a phone.
 */
function ToolColumns({
  matches,
  allTools,
  query,
}: {
  matches: Match[];
  allTools: readonly CatalogTool[];
  query: string;
}) {
  const half = Math.ceil(matches.length / 2);
  const columns = [matches.slice(0, half), matches.slice(half)].filter((list) => list.length > 0);

  return (
    <div className="lg:grid lg:grid-cols-2 lg:items-start lg:gap-x-14">
      {columns.map((column, index) => (
        <ul key={index}>
          {column.map(({ tool, matchedText }) => (
            <TldrToolCard
              key={tool.id}
              tool={tool}
              allTools={allTools}
              query={query}
              matchedText={matchedText}
            />
          ))}
        </ul>
      ))}
    </div>
  );
}

function ToolSection({
  id,
  title,
  count,
  children,
  description,
  className,
}: {
  id: string;
  title: string;
  count: number;
  description: string;
  children: ReactNode;
  className?: string;
}) {
  return (
    <section
      id={id}
      aria-labelledby={`${id}-heading`}
      className={cn("scroll-mt-32 md:scroll-mt-24", className)}
    >
      <div className="flex flex-wrap items-baseline justify-between gap-x-8 gap-y-1 border-b border-border pb-3">
        <h2 id={`${id}-heading`} className="font-mono text-xl font-bold tracking-tight">
          {title} <span className="font-normal text-muted-foreground">{count}</span>
        </h2>
        <p className="text-sm text-muted-foreground max-sm:hidden">{description}</p>
      </div>
      {children}
    </section>
  );
}

export function TldrToolGrid({ tools }: TldrToolGridProps) {
  const searchInputRef = useRef<HTMLInputElement>(null);
  const [searchQuery, setSearchQuery] = useState("");
  const [category, setCategory] = useState<CategoryFilter>("all");

  const matches = useMemo(() => matchTools(tools, searchQuery), [searchQuery, tools]);
  const coreMatches =
    category === "supporting" ? [] : matches.filter(({ tool }) => tool.category === "core");
  const supportingMatches =
    category === "core" ? [] : matches.filter(({ tool }) => tool.category === "supporting");
  const shown = coreMatches.length + supportingMatches.length;
  const isSearching = searchQuery.trim().length > 0;

  const reset = useCallback(() => {
    setSearchQuery("");
    setCategory("all");
  }, []);

  // Keyboard shortcut: "/" to focus search
  useEffect(() => {
    const handleKeyDown = (e: KeyboardEvent) => {
      // Leave browser/IME chords and typing inside other controls alone:
      // Cmd+/ and Ctrl+/ are user shortcuts, and contenteditable/select
      // targets are not caught by a tagName check.
      if (e.isComposing || e.metaKey || e.ctrlKey || e.altKey) return;
      const insideControl = isInteractiveKeyboardTarget(e.target);
      // Focus search on "/" key (when not in an input)
      if (e.key === "/" && !insideControl) {
        e.preventDefault();
        searchInputRef.current?.focus();
      }
      // Clear search on Escape, but only from the search box itself
      if (e.key === "Escape" && searchQuery && e.target === searchInputRef.current) {
        setSearchQuery("");
        searchInputRef.current?.blur();
      }
    };

    window.addEventListener("keydown", handleKeyDown);
    return () => window.removeEventListener("keydown", handleKeyDown);
  }, [searchQuery]);

  // /tldr#ntm opens that tool. "Works with" links and the diagram use it too,
  // so the target may be hidden by the current search: clear it and try again.
  useEffect(() => {
    const openTool = (id: string) => {
      const entry = document.getElementById(id);
      const details = entry?.querySelector("details");
      if (!entry || !details) return false;
      details.open = true;
      entry.scrollIntoView({ block: "start" });
      return true;
    };

    const openFromHash = () => {
      const id = window.location.hash.slice(1);
      if (!tools.some((tool) => tool.id === id) || openTool(id)) return;
      reset();
      // Two frames: one for React to render the full list, one for layout.
      requestAnimationFrame(() => requestAnimationFrame(() => openTool(id)));
    };

    openFromHash();
    window.addEventListener("hashchange", openFromHash);
    return () => window.removeEventListener("hashchange", openFromHash);
  }, [tools, reset]);

  return (
    <div>
      <FilterBar
        query={searchQuery}
        onQueryChange={setSearchQuery}
        searchLabel="Search flywheel tools"
        placeholder="Search by name or feature"
        inputRef={searchInputRef}
        shortcut="/"
        filterLabel="Tool category"
        options={[
          { id: "all", label: "All tools" },
          { id: "core", label: "Core" },
          { id: "supporting", label: "Supporting" },
        ]}
        active={category}
        onSelect={setCategory}
        status={isSearching || category !== "all" ? `${shown} of ${tools.length}` : ""}
      />

      {shown === 0 && (
        <NoMatches action="Clear search" onReset={reset}>
          No {category === "all" ? "" : `${category} `}tools match “{searchQuery.trim()}”. Try
          “session”, “memory” or “search”.
        </NoMatches>
      )}

      {coreMatches.length > 0 && (
        <ToolSection
          id="core-tools"
          title="Core"
          count={coreMatches.length}
          description="Sessions, messages, tasks, checks, memory and safety"
          className="mt-8"
        >
          <ToolColumns matches={coreMatches} allTools={tools} query={searchQuery} />
        </ToolSection>
      )}

      {supportingMatches.length > 0 && (
        <ToolSection
          id="supporting-tools"
          title="Supporting"
          count={supportingMatches.length}
          description="One job each, for when you need it"
          className={coreMatches.length > 0 ? "mt-14" : "mt-8"}
        >
          <ToolColumns matches={supportingMatches} allTools={tools} query={searchQuery} />
        </ToolSection>
      )}
    </div>
  );
}

export default TldrToolGrid;
