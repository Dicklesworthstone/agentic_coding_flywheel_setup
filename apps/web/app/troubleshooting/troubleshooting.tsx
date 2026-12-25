"use client";

import { ArrowDown } from "lucide-react";
import { type CSSProperties, memo, type ReactNode, useMemo, useRef } from "react";
import { CommandCard } from "@/components/command-card";
import home from "@/components/home/home.module.css";
import { Catalog, CatalogEntry, findSentence, showEntry, useCatalogSearch, useEntryLinks } from "@/components/ui/catalog";
import { CodeBlock } from "@/components/ui/code-block";
import { Rich } from "@/components/ui/rich-text";
import { useTour } from "@/lib/hooks/useTour";
import { cn, spectrumRgb } from "@/lib/utils";
import { type Issue, STOPS } from "./issues";
import styles from "./troubleshooting.module.css";

/* -------------------------------------------------------------------- Search */

interface Problem extends Issue {
  /** Which stop on the way it belongs to, counting from 0. */
  stop: number;
}

const PROBLEMS: Problem[] = STOPS.flatMap((stop, i) => stop.issues.map((issue) => ({ ...issue, stop: i })));
/** The one most people meet first, then one from each stop in turn. */
const TOUR = [
  "ssh-connection-refused",
  "ssh-permission-denied",
  "claude-auth-fail",
  "ssh-timeout",
  "install-disk-full",
  "install-curl-fails",
  "agent-rate-limited",
  "session-disconnected",
].map((id) => PROBLEMS.find((problem) => problem.id === id)!);

const colour = (stop: number) => `rgb(${spectrumRgb(stop / (STOPS.length - 1))})`;
/** Words alone, so punctuation, line breaks and capitals don't stop a pasted error from matching. */
const words = (text: string) => ` ${text.toLowerCase().replace(/[^a-z0-9]+/g, " ").trim()} `;

interface Match {
  /** Under 1 when the text has this very error in it, going up as the match gets weaker. */
  rank: number;
  /** The sentence that matched, when it's one the closed entry doesn't show. */
  because: string | null;
}

function match(problem: Problem, query: string): Match | null {
  const typed = words(query);
  // A whole error pasted in contains what the screen says; a word or two typed in is contained by it.
  // The longer the line it contains, the surer the match: "curl: (28) Operation timed out" beats "Operation timed out".
  const surest = Math.max(0, ...problem.says.map(words).filter((line) => typed.includes(line)).map((line) => line.length));
  if (surest > 0) return { rank: 1 / surest, because: null };
  const partial = typed.trimEnd();
  if (partial === "") return null;
  if ([problem.title, problem.says[0]].some((line) => words(line).includes(partial))) return { rank: 1, because: null };
  const said = problem.says.find((line) => words(line).includes(partial));
  if (said) return { rank: 1, because: said };
  const because = findSentence(
    [...problem.why, ...problem.fixes.flatMap((fix) => [fix.title, fix.text, fix.command ?? "", fix.file?.text ?? ""]), problem.next ?? ""],
    query,
  );
  return because === null ? null : { rank: 2, because };
}

/* --------------------------------------------------------------------- Tower */

/** A signal falling from your laptop to your agents, going out at whichever stop has the problem. */
function Tower({ broken }: { broken: number }) {
  return (
    <div aria-hidden="true" className={styles.tower}>
      {STOPS.map((stop, i) => (
        <div
          key={stop.id}
          className={styles.floor}
          data-state={i < broken ? "lit" : i === broken ? "broken" : "dark"}
          style={{ "--i": i, "--c": colour(i), zIndex: STOPS.length - i } as CSSProperties}
        >
          <div className={styles.slab}>
            <svg viewBox="0 0 100 100" className={styles.crack}>
              <path d="M50 50 63 41 72 47 100 28M50 50 41 62 45 73 30 100M50 50 38 43 27 46 0 31M50 50 57 64 71 69 78 100M63 41 60 24 68 0M27 46 14 60 0 62" />
            </svg>
            <span />
            <span />
          </div>
          <div className={styles.beam}>
            <i />
          </div>
          <div className={styles.sparks}>
            {[-68, -44, -20, 16, 40, 66].map((x, n) => (
              <i key={x} style={{ "--x": `${x}px`, "--n": n } as CSSProperties} />
            ))}
          </div>
        </div>
      ))}
    </div>
  );
}

/* --------------------------------------------------------------------- Entry */

const Answer = memo(function Answer({
  problem,
  hidden,
  because,
}: {
  problem: Problem;
  hidden: boolean;
  because: string | null;
}) {
  return (
    <CatalogEntry
      id={problem.id}
      colour={colour(problem.stop)}
      title={problem.title}
      lead={<code className={styles.said}>{problem.says[0]}</code>}
      because={because}
      hidden={hidden}
      className={styles.entry}
    >
      <div className={styles.inside}>
        <div className={styles.about}>
          <div>
            <h4>Why it happens</h4>
            <ul>
              {problem.why.map((reason) => (
                <li key={reason}>
                  <Rich>{reason}</Rich>
                </li>
              ))}
            </ul>
          </div>
          {problem.says.length > 1 && (
            <div>
              <h4>You might also see</h4>
              <ul className={styles.also}>
                {problem.says.slice(1).map((line) => (
                  <li key={line}>
                    <code className={styles.said}>{line}</code>
                  </li>
                ))}
              </ul>
            </div>
          )}
        </div>

        <ol className={styles.fixes}>
          {problem.fixes.map((fix) => (
            <li key={fix.title}>
              <h4>{fix.title}</h4>
              <p>
                <Rich>{fix.text}</Rich>
              </p>
              {fix.command && (
                <CommandCard command={fix.command} windowsCommand={fix.windowsCommand} runLocation={fix.on} />
              )}
              {fix.file && <CodeBlock code={fix.file.text} filename={fix.file.name} />}
            </li>
          ))}
        </ol>

        {problem.next && (
          <p className={styles.next}>
            <b>Next time.</b> <Rich>{problem.next}</Rich>
          </p>
        )}
      </div>
    </CatalogEntry>
  );
});

/* ---------------------------------------------------------------------- Hero */

/** The problem on show. It moves on by itself, and only this renders again when it does, not the list below. */
const Hero = memo(function Hero({ best, children }: { best: Problem | null; children: ReactNode }) {
  const heroRef = useRef<HTMLDivElement>(null);
  const { turn, goTo, hold } = useTour(heroRef, { every: 6000, paused: best !== null });
  const problem = best ?? TOUR[turn % TOUR.length];

  return (
    <section className={styles.hero}>
      <div ref={heroRef} className={cn(home.gutter, styles.heroGrid)} {...hold}>
        <div className={styles.copy}>{children}</div>

        <div className={styles.screen}>
          <p>
            {best ? "That looks like" : "Say you see"}
            <code>{problem.says[0]}</code>
            {STOPS[problem.stop].stopsAt}.
          </p>
          <div className={styles.actions}>
            <a
              href={`#${problem.id}`}
              onClick={(event) => {
                event.preventDefault();
                showEntry(problem.id);
              }}
            >
              Show me the fix<span className="sr-only"> for {problem.title}</span>
              <ArrowDown aria-hidden="true" />
            </a>
            <button type="button" hidden={best !== null} onClick={() => goTo(turn + 1)}>
              Another one
            </button>
          </div>
        </div>

        {/* The signal falls from floor to floor, in step. */}
        <div className={styles.stage} data-scene>
          <Tower broken={problem.stop} />
          <ol className={styles.stops}>
            {STOPS.map((stop, i) => (
              <li
                key={stop.id}
                data-state={i < problem.stop ? "lit" : i === problem.stop ? "broken" : "dark"}
                style={{ "--i": i, "--c": colour(i) } as CSSProperties}
              >
                <a href={`#${stop.id}`}>{stop.title}</a>
              </li>
            ))}
          </ol>
        </div>
      </div>
    </section>
  );
});

/* ---------------------------------------------------------------------- Page */

export function Troubleshooting({ children }: { children: ReactNode }) {
  const search = useCatalogSearch();
  useEntryLinks(search.clear);

  const query = search.query.trim().toLowerCase();
  const matches = useMemo(
    () => new Map(PROBLEMS.flatMap((problem) => {
      const found = query ? match(problem, query) : { rank: 0, because: null };
      return found ? [[problem.id, found] as const] : [];
    })),
    [query],
  );
  const best = useMemo(() => {
    if (!query || matches.size === 0) return null;
    const rank = (problem: Problem) => matches.get(problem.id)?.rank ?? Infinity;
    return PROBLEMS.reduce((a, b) => (rank(b) < rank(a) ? b : a));
  }, [matches, query]);
  const groups = useMemo(
    () =>
      STOPS.map(({ id, title, note, issues }) => ({
        id,
        title,
        note,
        count: issues.length,
        hidden: !issues.some((issue) => matches.has(issue.id)),
        children: PROBLEMS.filter((each) => STOPS[each.stop].id === id).map((each) => (
          <Answer key={each.id} problem={each} hidden={!matches.has(each.id)} because={matches.get(each.id)?.because ?? null} />
        )),
      })),
    [matches],
  );

  return (
    <>
      <Hero best={best}>{children}</Hero>

      <Catalog
        label="Paste your error"
        search={search}
        groupsLabel="Where it stops"
        noun="problems"
        found={matches.size}
        total={PROBLEMS.length}
        groups={groups}
        nothing={
          <>
            I don&apos;t have that one. Try just the last line of the error, or ask an agent: paste
            the whole thing in and tell it what you were doing.
          </>
        }
      />
    </>
  );
}
