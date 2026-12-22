"use client";

import { Search, X } from "lucide-react";
import { type ReactNode, type RefObject, useRef } from "react";
import { cn } from "@/lib/utils";

interface FilterOption<T extends string> {
  id: T;
  label: string;
}

interface FilterBarProps<T extends string> {
  query: string;
  onQueryChange: (query: string) => void;
  /** Accessible name of the search field. */
  searchLabel: string;
  placeholder: string;
  inputRef?: RefObject<HTMLInputElement | null>;
  /** The key that focuses the field, shown at its right end while it is empty. */
  shortcut?: string;
  /** Accessible name of the group of category buttons. */
  filterLabel: string;
  options: readonly FilterOption<T>[];
  active: T;
  onSelect: (id: T) => void;
  /** How much is showing, e.g. "12 of 40". Leave empty when everything is. */
  status: string;
}

/**
 * For anything below a FilterBar that an anchor can land on. It is the bar's
 * exact height, so the rule above a row tucks behind the bar's own border.
 */
export const belowFilterBar = "scroll-mt-[6.3125rem] md:scroll-mt-[4.3125rem]";

/**
 * Search plus one row of categories, pinned to the top of a reference page.
 * Pages that use it pass `sticky={false}` to SiteHeader: while someone scans a
 * long list, the search field is worth more at the top edge than the site menu.
 */
export function FilterBar<T extends string>({
  query,
  onQueryChange,
  searchLabel,
  placeholder,
  inputRef,
  shortcut,
  filterLabel,
  options,
  active,
  onSelect,
  status,
}: FilterBarProps<T>) {
  // An empty element marking where the bar rests when it is not pinned.
  const restRef = useRef<HTMLDivElement>(null);

  // Someone searching from halfway down a long list wants the first result, not
  // whatever the shorter list happens to have at that scroll position.
  const showFirstResult = () => {
    const rest = restRef.current;
    if (rest && rest.getBoundingClientRect().top < 0) {
      rest.scrollIntoView({ block: "start", behavior: "instant" });
    }
  };
  const changeQuery = (next: string) => {
    onQueryChange(next);
    showFirstResult();
  };
  const select = (id: T) => {
    onSelect(id);
    showFirstResult();
  };

  return (
    <>
      <div ref={restRef} />
      <div className="sticky top-0 z-20 border-b border-border bg-background max-sm:-mx-5 max-sm:px-5">
        <div className="flex flex-col md:flex-row md:items-center md:gap-8">
          <div className="relative min-w-0 flex-1 pt-3 md:min-w-72 md:py-3">
            <Search
              className="pointer-events-none absolute left-3.5 top-3 mt-3.5 size-4 text-muted-foreground"
              aria-hidden="true"
            />
            <input
              ref={inputRef}
              type="text"
              value={query}
              onChange={(event) => changeQuery(event.target.value)}
              placeholder={placeholder}
              aria-label={searchLabel}
              autoComplete="off"
              autoCapitalize="none"
              spellCheck={false}
              enterKeyHint="search"
              // 16px on phones: iOS zooms the page into any smaller field. No ring
              // utility: a text field always matches :focus-visible, so the
              // global outline shows on every click and one band is enough.
              className={cn(
                "h-11 w-full rounded-lg border border-border bg-card pl-10 text-base text-foreground transition-colors placeholder:text-muted-foreground hover:border-muted-foreground/60",
                query || status ? "pr-32" : "pr-12",
              )}
            />
            <div className="absolute right-0 top-3 flex h-11 items-center">
              <span
                role="status"
                aria-live="polite"
                className={cn("text-sm tabular-nums text-muted-foreground", !query && "pr-3.5")}
              >
                {status}
              </span>
              {query ? (
                <button
                  type="button"
                  onClick={() => {
                    changeQuery("");
                    // The button is about to disappear; do not drop focus with it.
                    const field = restRef.current?.nextElementSibling?.querySelector("input");
                    field?.focus({ preventScroll: true });
                  }}
                  aria-label="Clear search"
                  className="inline-flex size-11 items-center justify-center rounded-lg text-muted-foreground transition-colors hover:text-foreground focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
                >
                  <X className="size-4" aria-hidden="true" />
                </button>
              ) : (
                shortcut &&
                !status && (
                  <kbd className="mr-3 hidden rounded border border-border px-1.5 font-mono text-xs text-muted-foreground md:block">
                    {shortcut}
                  </kbd>
                )
              )}
            </div>
          </div>

          <div
            role="group"
            aria-label={filterLabel}
            className="scrollbar-hide -mx-3 flex overflow-x-auto md:mx-0 md:-mr-3 md:min-w-0"
          >
            {options.map((option) => {
              const selected = option.id === active;
              return (
                <button
                  key={option.id}
                  type="button"
                  aria-pressed={selected}
                  onClick={() => select(option.id)}
                  className={cn(
                    "relative h-11 shrink-0 whitespace-nowrap px-3 text-sm font-medium transition-colors md:h-[4.25rem]",
                    "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring",
                    selected
                      ? "text-foreground after:absolute after:inset-x-3 after:bottom-0 after:h-0.5 after:bg-primary"
                      : "text-muted-foreground hover:text-foreground",
                  )}
                >
                  {option.label}
                </button>
              );
            })}
          </div>
        </div>
      </div>
    </>
  );
}

/** What a list shows when nothing matches, with the way back. */
export function NoMatches({
  children,
  action,
  onReset,
}: {
  children: ReactNode;
  action: string;
  onReset: () => void;
}) {
  return (
    <div className="py-16">
      <p className="max-w-xl text-lg leading-relaxed text-muted-foreground">{children}</p>
      <button
        type="button"
        onClick={onReset}
        className="mt-3 inline-flex min-h-11 items-center rounded-sm font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
      >
        {action}
      </button>
    </div>
  );
}

/** Marks every occurrence of `query` in `text`. */
export function Highlight({ text, query }: { text: string; query: string }) {
  const needle = query.trim().toLowerCase();
  if (!needle) return text;

  const haystack = text.toLowerCase();
  const parts: ReactNode[] = [];
  let from = 0;
  for (let at = haystack.indexOf(needle); at !== -1; at = haystack.indexOf(needle, from)) {
    if (at > from) parts.push(text.slice(from, at));
    parts.push(
      <mark key={at} className="rounded-sm bg-primary/25 text-foreground">
        {text.slice(at, at + needle.length)}
      </mark>,
    );
    from = at + needle.length;
  }
  if (from < text.length) parts.push(text.slice(from));
  return <>{parts}</>;
}
