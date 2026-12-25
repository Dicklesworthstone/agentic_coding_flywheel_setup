"use client";

import { Plus, Search, X } from "lucide-react";
import { type CSSProperties, type ReactNode, startTransition, useCallback, useEffect, useRef, useState } from "react";
import { cn, isInteractiveKeyboardTarget } from "@/lib/utils";
import styles from "./catalog.module.css";
import { Rich } from "./rich-text";

export interface CatalogGroup {
  /** The section's id on the page, and where its link in the list of groups goes. */
  id: string;
  title: string;
  note?: ReactNode;
  count: number;
  /** Nothing in it matches the search. */
  hidden: boolean;
  children: ReactNode;
}

/** Opens an entry, a <details> with this id, from anywhere on the page. */
export function showEntry(id: string) {
  window.dispatchEvent(new CustomEvent("catalog:show", { detail: id }));
}

/** What's typed into a list's search box, and what the list is showing. */
export interface CatalogSearch {
  text: string;
  /** The same as `text`, or what it was a moment ago while someone's typing. */
  query: string;
  /** Shows the letter at once, and works out the list right after it. */
  type: (text: string) => void;
  /** Brings the whole list back at once, for going to something the search had hidden. */
  clear: () => void;
}

export function useCatalogSearch(): CatalogSearch {
  const [text, setText] = useState("");
  const [query, setQuery] = useState("");
  const type = useCallback((typed: string) => {
    setText(typed);
    startTransition(() => setQuery(typed));
  }, []);
  const clear = useCallback(() => {
    setText("");
    setQuery("");
  }, []);
  return { text, query, type, clear };
}

/** Lets showEntry and links like /tldr#dcg open an entry, clearing any search that hides it. */
export function useEntryLinks(clear: () => void) {
  useEffect(() => {
    const show = (id: string, focus = true) => {
      const entry = document.getElementById(id);
      if (!(entry instanceof HTMLDetailsElement)) return;
      clear();
      // It may only come back once the search has cleared.
      requestAnimationFrame(() =>
        requestAnimationFrame(() => {
          entry.open = true;
          entry.scrollIntoView({ block: "start" });
          if (focus) entry.querySelector("summary")?.focus({ preventScroll: true });
          history.replaceState(history.state, "", `#${id}`);
        }),
      );
    };
    const fromHash = (event?: Event) => {
      // On arrival the browser has already put Tab at the entry, so a focus ring would only be noise.
      show(window.location.hash.slice(1), event !== undefined);
    };
    const onShow = (event: Event) => show((event as CustomEvent<string>).detail);
    fromHash();
    window.addEventListener("catalog:show", onShow);
    window.addEventListener("hashchange", fromHash);
    return () => {
      window.removeEventListener("catalog:show", onShow);
      window.removeEventListener("hashchange", fromHash);
    };
  }, [clear]);
}

/** The sentence a search is in, to show why an entry matched on something it isn't showing. */
export function findSentence(texts: string[], query: string): string | null {
  const has = (text: string) => text.toLowerCase().includes(query);
  const text = texts.find(has);
  if (text === undefined) return null;
  if (text.length <= 130) return text;
  // A full stop inside "bv --robot" or "v3.1" doesn't end a sentence.
  return text.split(/(?<=[.!?])\s+(?=[A-Z'(])/).find(has) ?? text;
}

/** One thing in the list: its name and a line about it, opening to the rest. */
export function CatalogEntry({
  id,
  colour,
  title,
  lead,
  because,
  hidden,
  open,
  className,
  children,
}: {
  id: string;
  colour: string;
  title: ReactNode;
  lead: ReactNode;
  /** The sentence a search matched, when it's one the closed entry doesn't show. */
  because: string | null;
  hidden: boolean;
  open?: boolean;
  className?: string;
  children: ReactNode;
}) {
  return (
    <details id={id} className={cn(styles.entry, className)} style={{ "--c": colour } as CSSProperties} hidden={hidden} open={open}>
      <summary>
        <h3>{title}</h3>
        <div>
          {lead}
          {because && (
            <p className={styles.because}>
              <Rich>{because}</Rich>
            </p>
          )}
        </div>
        <Plus aria-hidden="true" />
      </summary>
      {children}
    </details>
  );
}

/**
 * A long list with a search box and its groups down the side. The page does the
 * matching: it holds the search and says how much it found.
 */
export function Catalog({
  label,
  search: { text, query, type },
  groupsLabel,
  noun,
  found,
  total,
  groups,
  nothing,
}: {
  /** The search box's name and placeholder. */
  label: string;
  search: CatalogSearch;
  /** The name of the list of groups, for screen readers. */
  groupsLabel: string;
  /** What's being counted, as in "3 of 27 tools". */
  noun: string;
  found: number;
  total: number;
  /** The same array until the query changes, or every letter waits for the whole list. */
  groups: CatalogGroup[];
  /** Shown when a search finds nothing. */
  nothing: ReactNode;
}) {
  const [current, setCurrent] = useState(groups[0].id);
  const inputRef = useRef<HTMLInputElement>(null);
  const listRef = useRef<HTMLDivElement>(null);
  const searching = query.trim() !== "";

  useEffect(() => {
    const onKeyDown = (event: KeyboardEvent) => {
      // Cmd+/ and Ctrl+/ belong to the browser, and "/" typed into a field is just a slash.
      if (event.key !== "/" || event.isComposing || event.metaKey || event.ctrlKey || event.altKey) return;
      if (isInteractiveKeyboardTarget(event.target)) return;
      event.preventDefault();
      inputRef.current?.focus();
    };
    window.addEventListener("keydown", onKeyDown);
    return () => window.removeEventListener("keydown", onKeyDown);
  }, []);

  // Light the group being read in the list on the left.
  useEffect(() => {
    const list = listRef.current;
    if (!list) return;
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) if (entry.isIntersecting) setCurrent(entry.target.id);
      },
      { rootMargin: "-30% 0px -65%" },
    );
    for (const section of list.querySelectorAll("section")) observer.observe(section);
    return () => observer.disconnect();
  }, []);

  return (
    <div className={styles.catalog}>
      <div className={styles.rail}>
        <div className={styles.search}>
          <Search aria-hidden="true" />
          <input
            ref={inputRef}
            type="text"
            value={text}
            onChange={(event) => type(event.target.value)}
            onKeyDown={(event) => event.key === "Escape" && type("")}
            placeholder={label}
            aria-label={label}
            autoComplete="off"
            autoCapitalize="off"
            spellCheck={false}
          />
          {text ? (
            <button
              type="button"
              aria-label="Clear search"
              onClick={() => {
                type("");
                inputRef.current?.focus();
              }}
            >
              <X aria-hidden="true" />
            </button>
          ) : (
            <kbd aria-hidden="true">/</kbd>
          )}
        </div>
        <p role="status" className={cn(styles.found, !searching && "sr-only")}>
          {searching && (found === 0 ? "Nothing matches that" : `${found} of ${total} ${noun}`)}
        </p>
        <nav aria-label={groupsLabel} className={styles.groups} hidden={searching}>
          {groups.map(({ id, title, count }) => (
            <a key={id} href={`#${id}`} aria-current={current === id || undefined}>
              {title}
              <span aria-hidden="true">{count}</span>
            </a>
          ))}
        </nav>
      </div>

      <div ref={listRef} className={styles.list}>
        {groups.map(({ id, title, note, hidden, children }) => (
          <section key={id} id={id} aria-labelledby={`${id}-title`} hidden={hidden}>
            <h2 id={`${id}-title`}>{title}</h2>
            {note && <p className={styles.note}>{note}</p>}
            {children}
          </section>
        ))}
        {found === 0 && <p className={styles.nothing}>{nothing}</p>}
      </div>
    </div>
  );
}
