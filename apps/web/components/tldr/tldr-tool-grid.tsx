"use client";

import { Search, X } from "lucide-react";
import { useEffect, useMemo, useRef, useState } from "react";
import { cn, isInteractiveKeyboardTarget } from "@/lib/utils";
import styles from "./tldr.module.css";
import { type CatalogTool, TldrToolCard } from "./tldr-tool-card";

export interface CatalogJob {
  id: string;
  title: string;
  tools: CatalogTool[];
}

/** Opens a tool's entry and brings it into view, clearing any search that hides it. */
export function showTool(id: string) {
  window.dispatchEvent(new CustomEvent("tldr:show", { detail: id }));
}

/** Why a tool matches: "" when the closed entry already shows it, null when it doesn't match. */
function match(tool: CatalogTool, query: string): string | null {
  const has = (text: string) => text.toLowerCase().includes(query);
  if ([tool.short, tool.name, tool.sentence, tool.cli ?? ""].some(has)) return "";
  const line = [...tool.features, `Built with ${tool.builtWith.join(", ")}`, tool.command ?? "", tool.what, tool.why].find(has);
  if (line === undefined) return null;
  if (line.length <= 130) return line;
  // Just the sentence it's in. A full stop inside "bv --robot" or "v3.1" doesn't end one.
  return line.split(/(?<=[.!?])\s+(?=[A-Z'(])/).find(has) ?? line;
}

export function TldrToolGrid({ jobs, first }: { jobs: CatalogJob[]; first: string }) {
  const [text, setText] = useState("");
  const [job, setJob] = useState(jobs[0].id);
  const inputRef = useRef<HTMLInputElement>(null);
  const listRef = useRef<HTMLDivElement>(null);

  const query = text.trim().toLowerCase();
  const total = useMemo(() => jobs.reduce((sum, { tools }) => sum + tools.length, 0), [jobs]);
  const matches = useMemo(
    () => new Map(jobs.flatMap(({ tools }) => tools.map((tool) => [tool.id, match(tool, query)] as const))),
    [jobs, query],
  );
  const found = [...matches.values()].filter((why) => why !== null).length;

  // Names on the wheel, "works with" links and /tldr#dcg all end up here.
  useEffect(() => {
    const show = (id: string, focus = true) => {
      setText("");
      // The entry may only come back once the search has cleared.
      requestAnimationFrame(() =>
        requestAnimationFrame(() => {
          const entry = document.getElementById(id);
          if (!(entry instanceof HTMLDetailsElement)) return;
          entry.open = true;
          entry.scrollIntoView({ block: "start" });
          if (focus) entry.querySelector("summary")?.focus({ preventScroll: true });
          history.replaceState(history.state, "", `#${id}`);
        }),
      );
    };
    const fromHash = (event?: Event) => {
      const id = decodeURIComponent(window.location.hash.slice(1));
      // On arrival the browser has already put Tab at the entry, so a focus ring would only be noise.
      if (jobs.some(({ tools }) => tools.some((tool) => tool.id === id))) show(id, event !== undefined);
    };
    const onShow = (event: Event) => show((event as CustomEvent<string>).detail);
    fromHash();
    window.addEventListener("tldr:show", onShow);
    window.addEventListener("hashchange", fromHash);
    return () => {
      window.removeEventListener("tldr:show", onShow);
      window.removeEventListener("hashchange", fromHash);
    };
  }, [jobs]);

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

  // Light the job being read in the list on the left.
  useEffect(() => {
    const list = listRef.current;
    if (!list) return;
    const observer = new IntersectionObserver(
      (entries) => {
        for (const entry of entries) if (entry.isIntersecting) setJob(entry.target.id);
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
            onChange={(event) => setText(event.target.value)}
            onKeyDown={(event) => event.key === "Escape" && setText("")}
            placeholder="Search the tools"
            aria-label="Search the tools"
            autoComplete="off"
            autoCapitalize="off"
            spellCheck={false}
          />
          {text ? (
            <button
              type="button"
              aria-label="Clear search"
              onClick={() => {
                setText("");
                inputRef.current?.focus();
              }}
            >
              <X aria-hidden="true" />
            </button>
          ) : (
            <kbd aria-hidden="true">/</kbd>
          )}
        </div>
        <p role="status" className={cn(styles.found, !query && "sr-only")}>
          {query && (found === 0 ? "Nothing matches that" : `${found} of ${total} tools`)}
        </p>
        <nav aria-label="Jobs" className={styles.jobs} hidden={query !== ""}>
          {jobs.map(({ id, title, tools }) => (
            <a key={id} href={`#${id}`} aria-current={job === id || undefined}>
              {title}
              <span aria-hidden="true">{tools.length}</span>
            </a>
          ))}
        </nav>
      </div>

      <div ref={listRef} className={styles.list}>
        {jobs.map(({ id, title, tools }) => (
          <section key={id} id={id} aria-labelledby={`${id}-title`} hidden={tools.every((tool) => matches.get(tool.id) === null)}>
            <h2 id={`${id}-title`}>{title}</h2>
            {tools.map((tool) => {
              const why = matches.get(tool.id) ?? null;
              return <TldrToolCard key={tool.id} tool={tool} hidden={why === null} because={query && why ? why : null} open={tool.id === first} />;
            })}
          </section>
        ))}
        {found === 0 && (
          <p className={styles.nothing}>
            I don&apos;t have a tool for &ldquo;{text.trim()}&rdquo; yet. Try a job instead, like
            &ldquo;search&rdquo;, &ldquo;memory&rdquo; or &ldquo;release&rdquo;.
          </p>
        )}
      </div>
    </div>
  );
}
