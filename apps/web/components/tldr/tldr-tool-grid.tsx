"use client";

import { useMemo } from "react";
import { Catalog, findSentence, useCatalogSearch, useEntryLinks } from "@/components/ui/catalog";
import { type CatalogTool, TldrToolCard } from "./tldr-tool-card";

export interface CatalogJob {
  id: string;
  title: string;
  tools: CatalogTool[];
}

/** Why a tool matches: "" when the closed entry already shows it, null when it doesn't match. */
function match(tool: CatalogTool, query: string): string | null {
  const has = (text: string) => text.toLowerCase().includes(query);
  if ([tool.short, tool.name, tool.sentence, tool.cli ?? ""].some(has)) return "";
  return findSentence([...tool.features, `Built with ${tool.builtWith.join(", ")}`, tool.command ?? "", tool.what, tool.why], query);
}

export function TldrToolGrid({ jobs, first }: { jobs: CatalogJob[]; first: string }) {
  const search = useCatalogSearch();
  const query = search.query.trim().toLowerCase();
  const matches = useMemo(
    () => new Map(jobs.flatMap(({ tools }) => tools.map((tool) => [tool.id, match(tool, query)] as const))),
    [jobs, query],
  );
  const found = [...matches.values()].filter((why) => why !== null).length;
  const groups = useMemo(
    () =>
      jobs.map(({ id, title, tools }) => ({
        id,
        title,
        count: tools.length,
        hidden: tools.every((tool) => matches.get(tool.id) === null),
        children: tools.map((tool) => {
          const why = matches.get(tool.id) ?? null;
          return <TldrToolCard key={tool.id} tool={tool} hidden={why === null} because={query && why ? why : null} open={tool.id === first} />;
        }),
      })),
    [first, jobs, matches, query],
  );

  // Names on the wheel, "works with" links and /tldr#dcg all end up here.
  useEntryLinks(search.clear);

  return (
    <Catalog
      label="Search the tools"
      search={search}
      groupsLabel="Jobs"
      noun="tools"
      found={found}
      total={matches.size}
      groups={groups}
      nothing={
        <>
          I don&apos;t have a tool for &ldquo;{search.query.trim()}&rdquo; yet. Try a job instead, like
          &ldquo;search&rdquo;, &ldquo;memory&rdquo; or &ldquo;release&rdquo;.
        </>
      }
    />
  );
}
