"use client";

import { ArrowRight, ChevronDown } from "lucide-react";
import Link from "next/link";
import { Fragment, useCallback, useEffect, useMemo, useRef, useState } from "react";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { belowFilterBar, FilterBar, Highlight, NoMatches } from "@/components/tldr/filter-bar";
import { getJargon, jargonDictionary } from "@/lib/jargon";
import { cn } from "@/lib/utils";

type GlossaryCategory = "all" | "shell" | "networking" | "tools" | "concepts";

const CATEGORY_LABELS: Record<GlossaryCategory, string> = {
  all: "All",
  shell: "Shell",
  networking: "Networking",
  tools: "Tools",
  concepts: "Concepts",
};

const CATEGORY_ORDER: GlossaryCategory[] = ["all", "networking", "shell", "tools", "concepts"];
const CATEGORY_OPTIONS = CATEGORY_ORDER.map((id) => ({ id, label: CATEGORY_LABELS[id] }));

type LearnMoreLink = {
  href: string;
  label: string;
};

const LEARN_MORE: Partial<Record<string, LearnMoreLink>> = {
  ssh: { href: "/learn/ssh-basics", label: "Learn: SSH basics" },
  "ssh-key": { href: "/wizard/generate-ssh-key", label: "Wizard: Generate SSH key" },
  vps: { href: "/wizard/rent-vps", label: "Wizard: Rent a VPS" },
  tmux: { href: "/learn/tmux-basics", label: "Learn: tmux basics" },
  ntm: { href: "/learn/ntm-core", label: "Learn: NTM command center" },
  "agent-mail": { href: "/learn/flywheel-loop", label: "Learn: The flywheel loop" },
  beads: { href: "/learn/flywheel-loop", label: "Learn: The flywheel loop" },
  codex: { href: "/learn/agent-commands", label: "Learn: Agent commands" },
  "claude-code": { href: "/learn/agent-commands", label: "Learn: Agent commands" },
  "gemini-cli": { href: "/learn/agent-commands", label: "Learn: Agent commands" },
};

type GlossaryEntry = {
  key: string;
  category: Exclude<GlossaryCategory, "all">;
  term: string;
  short: string;
  long: string;
  analogy?: string;
  why?: string;
  related?: string[];
  learnMore?: LearnMoreLink;
  searchable: string;
};

function categorizeKey(key: string): Exclude<GlossaryCategory, "all"> {
  const k = key.toLowerCase();

  if (/(ssh|vps|ip-address|hostname|port|tailscale|dns|firewall|fingerprint)/.test(k)) {
    return "networking";
  }

  if (
    /(terminal|command-line|shell|zsh|bash|oh-my-zsh|p10k|powerlevel10k|alias|path|env|tmux|session|zoxide|atuin|fzf)/.test(
      k,
    )
  ) {
    return "shell";
  }

  if (
    /(git|github|repo|repository|clone|branch|commit|pull-request)/.test(k) ||
    /(bun|uv|rust|cargo|go|docker|wrangler|supabase|vercel|vault|jq|rg|ripgrep|lazygit|ast-grep)/.test(
      k,
    )
  ) {
    return "tools";
  }

  return "concepts";
}

function buildSearchable(entry: Omit<GlossaryEntry, "searchable">): string {
  return [
    entry.key,
    entry.term,
    entry.short,
    entry.long,
    entry.analogy ?? "",
    entry.why ?? "",
    ...(entry.related ?? []),
  ]
    .join(" ")
    .toLowerCase();
}

const ALPHABET = [..."ABCDEFGHIJKLMNOPQRSTUVWXYZ"];

/** The heading an entry is filed under. Anything that is not a letter goes last, under "#". */
function letterOf(term: string): string {
  const first = term[0]?.toUpperCase() ?? "";
  return ALPHABET.includes(first) ? first : "#";
}

function groupByLetter(entries: GlossaryEntry[]): { letter: string; entries: GlossaryEntry[] }[] {
  const groups = new Map<string, GlossaryEntry[]>();
  for (const entry of entries) {
    const letter = letterOf(entry.term);
    groups.set(letter, [...(groups.get(letter) ?? []), entry]);
  }
  return [...groups].map(([letter, group]) => ({ letter, entries: group }));
}

function EntryRow({ entry, query }: { entry: GlossaryEntry; query: string }) {
  // The two asides after the definition, in the order they help most.
  const notes = [
    { title: "Why we use it", body: entry.why },
    { title: "Think of it like this", body: entry.analogy },
  ].filter((note) => note.body);

  return (
    <details
      id={entry.key}
      className={cn("group border-b border-border last:border-b-0", belowFilterBar)}
    >
      <summary className="grid cursor-pointer list-none grid-cols-[minmax(0,1fr)_1.25rem] items-start gap-x-4 rounded-sm py-3 focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring md:py-3.5 [&::-webkit-details-marker]:hidden">
        <div className="min-w-0 md:grid md:grid-cols-[13rem_minmax(0,1fr)] md:gap-x-8">
          <h3 className="font-semibold leading-6">
            <Highlight text={entry.term} query={query} />
          </h3>
          <p className="text-[0.9375rem] leading-6 text-muted-foreground">
            <Highlight text={entry.short} query={query} />
          </p>
        </div>
        <ChevronDown
          className="mt-0.5 size-5 text-muted-foreground transition-transform group-open:rotate-180"
          aria-hidden="true"
        />
      </summary>

      <div className="max-w-[44rem] space-y-5 pb-8 pt-2 leading-relaxed md:ml-60">
        <p>
          <Highlight text={entry.long} query={query} />
        </p>

        {notes.map((note) => (
          <div key={note.title}>
            <h4 className="text-sm font-semibold">{note.title}</h4>
            <p className="mt-1 text-muted-foreground">
              <Highlight text={note.body ?? ""} query={query} />
            </p>
          </div>
        ))}

        {(entry.related?.length ?? 0) > 0 && (
          <div>
            <h4 className="text-sm font-semibold">Related</h4>
            <p className="mt-1 leading-loose text-muted-foreground">
              {entry.related?.map((key, index) => {
                const term = getJargon(key)?.term;
                return (
                  <Fragment key={key}>
                    {index > 0 && ", "}
                    {term ? (
                      // A plain anchor, not next/link: only a native hash
                      // navigation fires the `hashchange` that opens the entry.
                      <a
                        href={`#${encodeURIComponent(key)}`}
                        className="rounded-sm py-2 font-medium text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                      >
                        {term}
                      </a>
                    ) : (
                      key
                    )}
                  </Fragment>
                );
              })}
            </p>
          </div>
        )}

        {entry.learnMore && (
          <Link
            href={entry.learnMore.href}
            className="inline-flex min-h-11 items-center gap-2 rounded-sm font-medium text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
          >
            {entry.learnMore.label}
            <ArrowRight className="size-4" aria-hidden="true" />
          </Link>
        )}
      </div>
    </details>
  );
}

export default function GlossaryPage() {
  const [query, setQuery] = useState("");
  const [category, setCategory] = useState<GlossaryCategory>("all");

  const entries = useMemo<GlossaryEntry[]>(() => {
    const all: GlossaryEntry[] = Object.entries(jargonDictionary).map(([key, value]) => {
      const base: Omit<GlossaryEntry, "searchable"> = {
        key,
        category: categorizeKey(key),
        term: value.term,
        short: value.short,
        long: value.long,
        analogy: value.analogy,
        why: value.why,
        related: value.related,
        learnMore: LEARN_MORE[key],
      };
      return { ...base, searchable: buildSearchable(base) };
    });

    all.sort((a, b) => a.term.localeCompare(b.term, undefined, { sensitivity: "base" }));

    return all;
  }, []);

  const filtered = useMemo(() => {
    const q = query.trim().toLowerCase();
    return entries.filter((entry) => {
      if (category !== "all" && entry.category !== category) {
        return false;
      }
      if (q.length === 0) return true;
      return entry.searchable.includes(q);
    });
  }, [entries, query, category]);
  const needle = query.trim().toLowerCase();
  const isFiltered = needle.length > 0 || category !== "all";
  const groups = groupByLetter(filtered);
  // Searching "key" should answer with "API Key" and "SSH Key", not with the
  // first term in the alphabet whose definition happens to use the word.
  const isNamed = (entry: GlossaryEntry) =>
    entry.term.toLowerCase().includes(needle) || entry.key.includes(needle);
  const named = filtered.filter(isNamed);
  const mentioned = filtered.filter((entry) => !isNamed(entry));

  const resetFilters = useCallback(() => {
    setQuery("");
    setCategory("all");
  }, []);

  // The hash handler below reads the current filters through refs so that it
  // can stay subscribed to hash changes only. Re-running it on every query
  // keystroke used to wipe the query and scroll the page mid-word.
  const queryRef = useRef(query);
  const categoryRef = useRef(category);
  useEffect(() => {
    queryRef.current = query;
    categoryRef.current = category;
  }, [query, category]);

  // If the user lands on /glossary#some-key, scroll to it and open the entry.
  // Runs on mount and on `hashchange` only, never on filter changes.
  useEffect(() => {
    const openByKey = (key: string): boolean => {
      const target = document.getElementById(key);
      if (!target) return false;

      // Open the <details> element if the id is set on the wrapper.
      if (target instanceof HTMLDetailsElement) {
        target.open = true;
      } else {
        const details = target.closest("details");
        if (details instanceof HTMLDetailsElement) {
          details.open = true;
        }
      }

      const still = window.matchMedia("(prefers-reduced-motion: reduce)").matches;
      target.scrollIntoView({ behavior: still ? "auto" : "smooth", block: "start" });
      return true;
    };

    const openFromHash = () => {
      const raw = window.location.hash.replace(/^#/, "");
      if (!raw) return;

      let key: string;
      try {
        key = decodeURIComponent(raw);
      } catch {
        return;
      }

      if (openByKey(key)) return;

      const keyExists = entries.some((entry) => entry.key === key);
      if (!keyExists) return;

      // The entry exists but the current filters hide it. Only a hash
      // navigation reaches this point, so clearing the filters is what the
      // visitor asked for; a keystroke can never trigger it.
      const needsFilterReset = queryRef.current.length > 0 || categoryRef.current !== "all";
      if (!needsFilterReset) return;

      setQuery("");
      setCategory("all");

      // Wait for filtered results to render, then retry opening target.
      requestAnimationFrame(() => {
        requestAnimationFrame(() => {
          openByKey(key);
        });
      });
    };

    openFromHash();
    window.addEventListener("hashchange", openFromHash);
    return () => window.removeEventListener("hashchange", openFromHash);
  }, [entries]);

  return (
    <>
      <SiteHeader themeable sticky={false} />
      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 pb-16 sm:px-8 sm:pb-24">
          <PageIntro title="Glossary" className="pb-6 sm:pb-8">
            {entries.length} terms from the wizard and the lessons, in plain English. Anywhere on
            this site, a word with a{" "}
            <span className="underline decoration-primary/40 decoration-dotted underline-offset-4">
              dotted underline
            </span>{" "}
            opens its definition.
          </PageIntro>

          <FilterBar
            query={query}
            onQueryChange={setQuery}
            searchLabel="Search glossary terms"
            placeholder="Search, for example SSH"
            filterLabel="Term category"
            options={CATEGORY_OPTIONS}
            active={category}
            onSelect={setCategory}
            status={isFiltered ? `${filtered.length} of ${entries.length}` : ""}
          />

          {filtered.length === 0 ? (
            <NoMatches action="Reset filters" onReset={resetFilters}>
              No terms match “{query.trim()}”
              {category !== "all" && ` in ${CATEGORY_LABELS[category]}`}. Try a shorter word.
            </NoMatches>
          ) : needle ? (
            <>
              {named.length > 0 && (
                <section aria-label="Matching terms" className="pt-3">
                  <h2 className="sr-only">Matching terms</h2>
                  {named.map((entry) => (
                    <EntryRow key={entry.key} entry={entry} query={query} />
                  ))}
                </section>
              )}
              {mentioned.length > 0 && (
                <section aria-labelledby="mentioned-heading" className="pt-10">
                  <h2
                    id="mentioned-heading"
                    className="border-b border-border pb-3 font-mono text-lg font-bold tracking-tight"
                  >
                    {named.length > 0 ? "Also mentioned in" : "Mentioned in"}{" "}
                    <span className="font-normal text-muted-foreground">{mentioned.length}</span>
                  </h2>
                  {mentioned.map((entry) => (
                    <EntryRow key={entry.key} entry={entry} query={query} />
                  ))}
                </section>
              )}
            </>
          ) : (
            <>
              {/* Phones search instead: 26 thumb-sized letters would push the
                  first definition off the screen. */}
              <nav
                aria-label="Jump to a letter"
                className="-ml-2.5 flex flex-wrap pt-5 font-mono text-sm max-md:hidden"
              >
                {ALPHABET.map((letter) =>
                  groups.some((group) => group.letter === letter) ? (
                    <a
                      key={letter}
                      href={`#letter-${letter}`}
                      className="inline-flex h-9 w-[1.875rem] items-center justify-center rounded-sm font-bold text-foreground transition-colors hover:text-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
                    >
                      {letter}
                    </a>
                  ) : (
                    <span
                      key={letter}
                      aria-hidden="true"
                      className="inline-flex h-9 w-[1.875rem] select-none items-center justify-center text-muted-foreground/50"
                    >
                      {letter}
                    </span>
                  ),
                )}
              </nav>

              <div className="max-md:pt-3">
                {groups.map((group) => (
                  <section
                    key={group.letter}
                    id={`letter-${group.letter}`}
                    aria-label={group.letter}
                    className={cn(
                      "border-t border-border first:border-t-0 md:grid md:grid-cols-[3rem_minmax(0,1fr)] md:first:border-t",
                      belowFilterBar,
                    )}
                  >
                    <h2 className="pt-4 font-mono text-sm font-bold text-primary md:text-lg md:leading-6">
                      {group.letter}
                    </h2>
                    <div className="min-w-0">
                      {group.entries.map((entry) => (
                        <EntryRow key={entry.key} entry={entry} query={query} />
                      ))}
                    </div>
                  </section>
                ))}
              </div>
            </>
          )}
        </div>
      </main>
      <SiteFooter />
    </>
  );
}
