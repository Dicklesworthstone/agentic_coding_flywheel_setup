"use client";

import {
  AlertTriangle,
  ArrowDown,
  ArrowRight,
  ArrowUp,
  ArrowUpRight,
  Check,
  ChevronDown,
  Copy,
  Info,
  Lightbulb,
  Link2,
  ListTree,
  SquareTerminal,
} from "lucide-react";
import { usePathname } from "next/navigation";
import {
  Activity,
  createContext,
  type CSSProperties,
  memo,
  type FocusEvent as ReactFocusEvent,
  type MouseEvent as ReactMouseEvent,
  type ReactNode,
  startTransition,
  useCallback,
  useContext,
  useEffect,
  useId,
  useMemo,
  useRef,
  useState,
  useSyncExternalStore,
} from "react";
import home from "@/components/home/home.module.css";
import { BottomSheet } from "@/components/ui/bottom-sheet";
import { Slab } from "@/components/ui/slab";
import {
  COPY_FAILURE_MESSAGE,
  COPY_SUCCESS_MESSAGE,
  useCopyFeedback,
} from "@/lib/hooks/useCopyFeedback";
import { formatMinutes, type GuidePart, guideSlug, readingMinutes } from "@/lib/guide-outlines";
import { type GuideSkill, skillUrl } from "@/lib/guide-skills";
import { useCameInHtml } from "@/lib/hooks/useCameInHtml";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn, primaryColour, safeGetItem, safeSetItem, spectrumRgb } from "@/lib/utils";
import styles from "./guide.module.css";
import {
  collectGuidePrompts,
  type LibraryPrompt,
  OPEN_PROMPT_LIBRARY_EVENT,
  PromptLibrary,
} from "./prompt-library";
import "./guides.css";

// Exhibits aren't re-exported here: both guides import this file, and each
// would then load the other's.

/** A part's own place on the spectrum, for its row in a list of parts. */
export function partRow(index: number, parts: number): CSSProperties {
  return { "--row": spectrumRgb(index / (parts - 1)) } as CSSProperties;
}

/** What a part is called where there's only room for a character or two. */
const partMark = (part: GuidePart) => part.number || "+";

/** A prompt, with the places to fill in marked. */
function markBlanks(text: string): ReactNode[] {
  return text.split(/(\[[A-Z_]+\])/g).map((words, i) => (i % 2 ? <mark key={i}>{words}</mark> : words));
}

// =============================================================================
// ARTICLE + OUTLINE
// =============================================================================
// The guide's outline (lib/guide-outlines.ts) is the single source for each
// part's number, title and colour.
const GuideOutlineContext = createContext<readonly GuidePart[]>([]);

/** How many of the guide's parts are on the page so far. */
const PartsShownContext = createContext(Number.POSITIVE_INFINITY);

const wait = (ms: number) => new Promise<void>((resolve) => { window.setTimeout(resolve, ms); });

/**
 * The outline and the article side by side. The article is thousands of
 * elements, and with all of them in one go the page before stayed on screen for
 * seconds on a phone. So when a link leads here the cover shows first, and the
 * parts join it below the screen, one at a time to keep the page moving. Not
 * when the server's HTML has them, or on the way back, when the browser
 * restores the reader's place.
 */
export function GuideBody({ parts, children }: { parts: number; children: ReactNode }) {
  const cameInHtml = useCameInHtml();
  const path = usePathname();
  // A link's address only takes effect once its page is on screen.
  const [shown, setShown] = useState(() => (cameInHtml || window.location.pathname === path ? parts : 0));

  useEffect(() => {
    if (shown >= parts) return;
    let isGone = false;
    const frame = requestAnimationFrame(async () => {
      if (shown === 0) {
        // The cover asks for its fonts when it's painted, after this. They would
        // have to wait for the parts, so give them up to a second to come first.
        await wait(0);
        await Promise.race([document.fonts.ready, wait(1000)]);
      }
      if (!isGone) startTransition(() => setShown(shown + 1));
    });
    return () => {
      isGone = true;
      cancelAnimationFrame(frame);
    };
  }, [shown, parts]);

  return (
    <PartsShownContext.Provider value={shown}>
      <div className={cn(home.gutter, styles.body)}>{children}</div>
    </PartsShownContext.Provider>
  );
}

export function GuideArticle({ outline, children }: { outline: readonly GuidePart[]; children: ReactNode }) {
  const shown = useContext(PartsShownContext);
  const before = useRef(shown);
  useEffect(() => {
    if (shown === before.current) return;
    before.current = shown;
    // The address may have pointed into this part before it was there.
    const target = document.getElementById(window.location.hash.slice(1));
    const newPart = document.getElementById(outline[shown - 1].id);
    if (target && newPart?.contains(target)) target.scrollIntoView();
  }, [shown, outline]);

  return (
    <GuideOutlineContext.Provider value={outline}>
      <article data-guide-article className={styles.article}>
        {shown > 0 && children}
      </article>
    </GuideOutlineContext.Provider>
  );
}

function isPlainLeftClick(e: ReactMouseEvent<HTMLElement>) {
  return !(e.defaultPrevented || e.button !== 0 || e.metaKey || e.ctrlKey || e.shiftKey || e.altKey);
}

/**
 * Scroll to a part, sub-heading or prompt, record it in history, and move
 * keyboard focus with the reader (without a second scroll).
 */
export function jumpToGuideTarget(id: string, smooth: boolean): boolean {
  const target = document.getElementById(id);
  if (!target) return false;
  target.scrollIntoView({ behavior: smooth ? "smooth" : "auto", block: "start" });
  window.history.pushState(null, "", `#${id}`);
  const focusTarget = target.matches("h2, h3")
    ? target
    : target.querySelector<HTMLElement>("h2, [data-prompt-text]");
  if (focusTarget) {
    if (!focusTarget.hasAttribute("tabindex")) focusTarget.setAttribute("tabindex", "-1");
    focusTarget.focus({ preventScroll: true });
  }
  if (target.hasAttribute("data-guide-prompt")) {
    // It lights up for a moment, to show which of several similar panels the jump landed on.
    target.removeAttribute("data-flash");
    void target.offsetWidth;
    target.setAttribute("data-flash", "");
    window.setTimeout(() => target.removeAttribute("data-flash"), 1600);
  }
  return true;
}

// =============================================================================
// THE READER'S PLACE
// =============================================================================
// Kept on this device only, so a long guide can be read in more than one go.
const placeKey = (path: string) => `guide-place:${path}`;

/** The part and the sub-heading the reader last stayed at. */
interface Place {
  part: string;
  at: string;
}

const noChanges = () => () => {};

function usePlace(items: readonly GuidePart[]): { index: number; at: string } | null {
  const path = usePathname();
  const saved = useSyncExternalStore(noChanges, () => safeGetItem(placeKey(path)), () => null);
  return useMemo(() => {
    if (!saved) return null;
    try {
      const { part, at } = JSON.parse(saved) as Place;
      const index = items.findIndex((item) => item.id === part);
      return index < 0 ? null : { index, at: String(at) };
    } catch {
      return null;
    }
  }, [saved, items]);
}

/** The cover's button: to the first part, or to where the reader left off. */
export function StartReading({ items }: { items: readonly GuidePart[] }) {
  const place = usePlace(items);
  const part = place ? items[place.index] : null;
  return (
    <a href={`#${place ? place.at : items[0].id}`} className={home.cta}>
      <span>
        {part ? (part.number ? `Pick up at part ${part.number}` : `Pick up at “${part.label}”`) : "Start reading"}
        <ArrowDown aria-hidden="true" className="size-5" />
      </span>
    </a>
  );
}

/** Every part as a bar as tall as it is long. A light stands on the one the reader was in. */
export function Skyline({ items }: { items: readonly GuidePart[] }) {
  const place = usePlace(items);
  const longest = Math.max(...items.map((item) => item.words));
  return (
    <ol role="list" className={styles.skyline} style={{ "--parts": items.length } as CSSProperties}>
      {items.map((item, i) => (
        <li key={item.id}>
          <a
            href={`#${item.id}`}
            data-here={place?.index === i ? "" : undefined}
            style={{ ...partRow(i, items.length), "--tall": (item.words / longest).toFixed(3) } as CSSProperties}
          >
            <i aria-hidden="true" />
            <b aria-hidden={item.number ? undefined : true}>{partMark(item)}</b>
            <strong>{item.label}</strong>
            <small>
              {readingMinutes(item.words)} min
              {place?.index === i && <span className="sr-only">, where you left off</span>}
            </small>
          </a>
        </li>
      ))}
    </ol>
  );
}

// =============================================================================
// GUIDE SECTION - A part: its opener, in its own colour, and its body
// =============================================================================
// Sub-headings read the enclosing section id so their fragment ids stay
// unique across the page (two sections may both have a "Why It Works").
const GuideSectionContext = createContext<string | null>(null);

export function GuideSection({ id, children }: { id: string; children: ReactNode }) {
  const outline = useContext(GuideOutlineContext);
  const shown = useContext(PartsShownContext);
  const index = outline.findIndex((part) => part.id === id);
  if (index < 0) throw new Error(`[guide] "${id}" is not in this guide's outline`);
  if (index >= shown) return null;
  const part = outline[index];
  const totalParts = outline.filter((entry) => entry.number).length;
  const headingId = `${id}-heading`;
  const rgb = spectrumRgb(index / (outline.length - 1));
  const [before, after] = part.title.split(part.lit);

  return (
    <section id={id} aria-labelledby={headingId} className={styles.part} style={primaryColour(rgb)}>
      <div aria-hidden="true" className={styles.air} />
      <header className={styles.opener}>
        {part.number && (
          <div className={styles.numeral}>
            <Slab rgb={rgb}>{part.number}</Slab>
          </div>
        )}
        <div className={styles.openerWords}>
          <p className={styles.partMeta}>
            {part.number ? (
              <>
                <b>Part {part.number}</b> of {totalParts},{" "}
              </>
            ) : (
              <>
                <b>In between</b>,{" "}
              </>
            )}
            {formatMinutes(readingMinutes(part.words))}
          </p>
          <h2 id={headingId} tabIndex={-1} className={styles.partTitle}>
            {part.number ? <span className="sr-only">Part {part.number}: </span> : null}
            {before}
            <span className={styles.lit}>{part.lit}</span>
            {after}
          </h2>
        </div>
        <div aria-hidden="true" className={styles.horizon}>
          <i />
        </div>
      </header>
      <GuideSectionContext.Provider value={id}>
        <div className={styles.flow}>
          {/* Always visible. It lets React take the page over one part at a time, so a
              tap while the page loads waits for its own part, not for all of them. */}
          <Activity>{children}</Activity>
        </div>
      </GuideSectionContext.Provider>
    </section>
  );
}

// =============================================================================
// SUBSECTION
// =============================================================================
export function SubSection({ title, children }: { title: string; children: ReactNode }) {
  const sectionId = useContext(GuideSectionContext);
  const slug = guideSlug(title);
  const id = sectionId ? `${sectionId}-${slug}` : slug;

  return (
    <div className={styles.sub}>
      <div className={styles.subTitle}>
        <a href={`#${id}`} aria-label={`Link to this part: ${title}`} className={styles.anchor}>
          <Link2 aria-hidden="true" />
        </a>
        <h3 id={id} data-guide-subsection={title}>
          {title}
        </h3>
      </div>
      <div className={styles.flow}>{children}</div>
    </div>
  );
}

// =============================================================================
// TEXT
// =============================================================================
export function P({ children, highlight }: { children: ReactNode; highlight?: boolean }) {
  return <p className={cn(styles.prose, highlight ? styles.lead : styles.text)}>{children}</p>;
}

export function BlockQuote({ children }: { children: ReactNode }) {
  return (
    <blockquote className={cn(styles.prose, styles.quote)}>
      <span aria-hidden="true" className="select-none">
        &ldquo;
      </span>
      <div>{children}</div>
    </blockquote>
  );
}

/** An emphasized term. */
export function Hl({ children }: { children: ReactNode }) {
  return <span className={styles.hl}>{children}</span>;
}

export function BulletList({ items }: { items: (string | ReactNode)[] }) {
  return (
    <ul role="list" className={cn(styles.prose, styles.text, styles.bullets)}>
      {items.map((item, i) => (
        <li key={i}>
          <span aria-hidden="true" />
          {item}
        </li>
      ))}
    </ul>
  );
}

export function NumberedList({ items }: { items: (string | ReactNode)[] }) {
  return (
    <ol role="list" className={cn(styles.prose, styles.text, styles.steps)}>
      {items.map((item, i) => (
        <li key={i}>
          <span aria-hidden="true" className="select-none">
            {i + 1}
          </span>
          <div>{item}</div>
        </li>
      ))}
    </ol>
  );
}

// =============================================================================
// CODE BLOCK - Commands and code
// =============================================================================
export function CodeBlock({
  code,
  language = "bash",
  filename,
  className,
}: {
  code: string;
  language?: string;
  filename?: string;
  className?: string;
}) {
  const { state, copy } = useCopyFeedback();
  const preRef = useRef<HTMLPreElement>(null);
  const text = code.trim();
  const label = filename ?? (language === "bash" ? "Terminal" : language);

  return (
    <figure data-guide-code className={cn(styles.panel, styles.code, className)}>
      <div className={styles.codeTop}>
        <span>{label}</span>
        <button
          type="button"
          onClick={() => void copy(text, { selectOnFailure: preRef.current })}
          aria-label={state === "copied" ? "Copied!" : "Copy to clipboard"}
        >
          {state === "copied" ? <Check aria-hidden="true" /> : <Copy aria-hidden="true" />}
          <span className="max-sm:hidden">{state === "copied" ? "Copied" : "Copy"}</span>
        </button>
      </div>
      <CopyStatus state={state} />
      {/* The focusable wrapper is the one scroll region; globals.css would
          otherwise make the <pre> scroll on its own as well. */}
      <div tabIndex={0} role="region" aria-label={`Code: ${label}`} className={styles.codeText}>
        <pre ref={preRef}>
          {text.split("\n").map((line, i) => (
            <code key={i}>
              {line.startsWith("$") ? (
                <>
                  <b className="select-none">$</b>
                  {line.slice(1)}
                </>
              ) : line.startsWith("#") ? (
                <i>{line}</i>
              ) : (
                line
              )}
            </code>
          ))}
        </pre>
      </div>
    </figure>
  );
}

function CopyStatus({ state }: { state: ReturnType<typeof useCopyFeedback>["state"] }) {
  return (
    <p role="status" aria-live="polite" className={state === "failed" ? styles.copyFailed : "sr-only"}>
      {state === "copied" ? COPY_SUCCESS_MESSAGE : state === "failed" ? COPY_FAILURE_MESSAGE : ""}
    </p>
  );
}

/** Says of the exhibit above it that its numbers are made up. */
export function IllustrativeDisclosure() {
  return (
    <p data-guide-disclosure className={styles.disclosure}>
      <Info aria-hidden="true" />
      <span>
        Illustrative simulation: scores, percentages, prices, timings, and agent state in this exhibit
        explain the mechanism; they are not measured benchmarks or performance guarantees.
      </span>
    </p>
  );
}

// =============================================================================
// PROMPT BLOCK - Copy-ready prompt with run notes
// =============================================================================
// Prompts longer than this start collapsed; Copy always copies the full text.
const PROMPT_COLLAPSE_LINES = 14;
const PROMPT_COLLAPSE_CHARS = 1100;

export function PromptBlock({
  title,
  prompt,
  where,
  whyItWorks,
}: {
  title: string;
  prompt: string;
  /** Where and when to run it (tool, session, timing). */
  where?: string;
  whyItWorks?: string;
}) {
  const { state, copy } = useCopyFeedback();
  const figureRef = useRef<HTMLElement>(null);
  const bodyRef = useRef<HTMLDivElement>(null);
  const bodyId = useId();
  const collapsible =
    prompt.split("\n").length > PROMPT_COLLAPSE_LINES || prompt.length > PROMPT_COLLAPSE_CHARS;
  const [expanded, setExpanded] = useState(false);

  const toggle = () => {
    if (expanded) {
      // Collapsing from the bottom of a long prompt would strand the reader
      // far below the panel; bring its top back into view first.
      const top = figureRef.current?.getBoundingClientRect().top ?? 0;
      if (top < 0) window.scrollBy({ top: top - 96 });
    }
    setExpanded(!expanded);
  };

  return (
    <figure ref={figureRef} id={`prompt-${guideSlug(title)}`} data-guide-prompt={title} className={styles.panel}>
      {/* The title must stay the first <span> and the copy button its sibling
          (see e2e "prompt headers keep full titles"). */}
      <div className={styles.panelTop}>
        <span>{title}</span>
        <button
          type="button"
          onClick={() => void copy(prompt, { selectOnFailure: bodyRef.current })}
          aria-label={`Copy prompt: ${title}`}
          className={styles.copyButton}
        >
          {state === "copied" ? <Check aria-hidden="true" /> : <Copy aria-hidden="true" />}
          <span className="max-sm:hidden">{state === "copied" ? "Copied" : "Copy"}</span>
        </button>
      </div>
      <CopyStatus state={state} />

      <div
        id={bodyId}
        ref={bodyRef}
        data-prompt-text
        tabIndex={0}
        aria-label={`Prompt text: ${title}`}
        role="region"
        className={cn(styles.promptText, collapsible && !expanded && styles.folded)}
      >
        {markBlanks(prompt)}
      </div>

      {collapsible && (
        <button type="button" aria-expanded={expanded} aria-controls={bodyId} onClick={toggle} className={styles.unfold}>
          {expanded ? "Show less" : "Show full prompt"}
          <ChevronDown aria-hidden="true" />
        </button>
      )}

      {(where || whyItWorks) && (
        <dl className={styles.promptNotes}>
          {where && (
            <div>
              <dt>Where and when</dt>
              <dd>{where}</dd>
            </div>
          )}
          {whyItWorks && (
            <div>
              <dt>Why it works</dt>
              <dd>{whyItWorks}</dd>
            </div>
          )}
        </dl>
      )}
    </figure>
  );
}

// =============================================================================
// DATA TABLE - Hairline rows; on phones each row is a short labelled list
// =============================================================================
// Explicit ARIA roles keep table semantics when the phone layout switches
// the rows to display:block (Safari drops them otherwise).
const SHORT_CELL_CHARS = 26;
// A small grid of short values (counts, flags) stays a real table on phones:
// as lists it would turn three rows into a screen and a half.
const COMPACT_TABLE_COLUMNS = 4;
const COMPACT_CELL_CHARS = 14;

export function DataTable({
  headers,
  rows,
}: {
  headers: string[];
  rows: (string | ReactNode)[][];
}) {
  const compact =
    headers.length <= COMPACT_TABLE_COLUMNS &&
    headers.every((header) => header.length <= COMPACT_CELL_CHARS + 6) &&
    rows.every((row) =>
      row.every((cell) => typeof cell === "string" && cell.length <= COMPACT_CELL_CHARS),
    );
  if (compact) return <CompactTable headers={headers} rows={rows as string[][]} />;

  // On phones a column of short values (commands, counts) sits on its
  // label's line; a column with any longer text goes underneath, so every
  // row of the table has the same shape.
  const inlineColumns = headers.map((_, column) =>
    rows.every((row) => {
      const cell = row[column];
      return typeof cell === "string" && cell.length <= SHORT_CELL_CHARS;
    }),
  );

  return (
    <div
      role="region"
      aria-label={`Table: ${headers.join(", ")}`}
      tabIndex={0}
      className={cn(styles.table, headers.length < 3 && styles.narrow)}
    >
      <table role="table" className={cn(headers.length >= 4 && "md:min-w-[40rem]")}>
        <thead role="rowgroup">
          <tr role="row">
            {headers.map((header) => (
              <th key={header} role="columnheader" scope="col">
                {header}
              </th>
            ))}
          </tr>
        </thead>
        <tbody role="rowgroup">
          {rows.map((row, rowIndex) => (
            <tr key={rowIndex} role="row">
              {row.map((cell, cellIndex) => (
                <td
                  key={cellIndex}
                  role="cell"
                  data-label={headers[cellIndex]}
                  data-inline={inlineColumns[cellIndex] ? "" : undefined}
                >
                  {cell}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

function CompactTable({ headers, rows }: { headers: string[]; rows: string[][] }) {
  return (
    <div
      role="region"
      aria-label={`Table: ${headers.join(", ")}`}
      tabIndex={0}
      className={cn(styles.table, styles.compact)}
    >
      <table>
        <thead>
          <tr>
            {headers.map((header) => (
              <th key={header} scope="col">
                {header}
              </th>
            ))}
          </tr>
        </thead>
        <tbody>
          {rows.map((row, rowIndex) => (
            <tr key={rowIndex}>
              {row.map((cell, cellIndex) =>
                cellIndex === 0 ? (
                  <th key={cellIndex} scope="row">
                    {cell}
                  </th>
                ) : (
                  <td key={cellIndex}>{cell}</td>
                ),
              )}
            </tr>
          ))}
        </tbody>
      </table>
    </div>
  );
}

// =============================================================================
// ASIDES
// =============================================================================
const TIP_VARIANTS = {
  tip: { label: "Tip", Icon: Lightbulb },
  warning: { label: "Warning", Icon: AlertTriangle },
  info: { label: "Note", Icon: Info },
} as const;

export function TipBox({
  children,
  variant = "tip",
}: {
  children: ReactNode;
  variant?: "tip" | "warning" | "info";
}) {
  const { label, Icon } = TIP_VARIANTS[variant];

  return (
    <div role="note" data-variant={variant} className={styles.tip}>
      <Icon aria-hidden="true" />
      <div>
        <p>{label}</p>
        <div>{children}</div>
      </div>
    </div>
  );
}

/** The jeffreys-skills.md skill that packages the step at hand. */
export function SkillNote({
  skills,
  children,
}: {
  skills: readonly GuideSkill[];
  /** Why the skill helps at this step; name each skill when there are several. */
  children: ReactNode;
}) {
  const label = skills.length > 1 ? "Skills for this step" : "Skill for this step";

  return (
    <div role="note" aria-label={label} className={styles.skill}>
      <div className={styles.skillTop}>
        <p>
          {label} <span>on jeffreys-skills.md</span>
        </p>
        <ul role="list">
          {skills.map((skill) => (
            <li key={skill}>
              <a href={skillUrl(skill)} target="_blank" rel="noopener noreferrer">
                <span>/{skill}</span>
                <ArrowUpRight aria-hidden="true" />
                <span className="sr-only"> (opens in a new tab)</span>
              </a>
            </li>
          ))}
        </ul>
      </div>
      <div className={styles.skillText}>{children}</div>
    </div>
  );
}

/** One number worth remembering. */
export function StatCard({
  value,
  label,
  sublabel,
}: {
  value: string;
  label: string;
  sublabel?: string;
}) {
  return (
    <div className={styles.stats}>
      <b>{value}</b>
      <strong>{label}</strong>
      {sublabel && <span>{sublabel}</span>}
    </div>
  );
}

// =============================================================================
// GUIDE NAV - "On this page": sticky sidebar (xl+) / sticky section rail
// =============================================================================
// One <nav> and one set of section links for every breakpoint: the links are
// restyled, never duplicated, so assistive tech and tests see a single
// navigation. Phones add a "Contents" sheet with sub-headings and progress;
// every width can open the prompt library.
export type GuideNavItem = GuidePart;

interface SubHeading {
  id: string;
  title: string;
}

/**
 * How far down the article the reader is. It changes all the time while the page
 * scrolls, so it isn't state of the nav: only the words that show it draw again.
 */
function createReading() {
  const listeners = new Set<VoidFunction>();
  let progress = 0;
  let minutes: number | null = null;
  return {
    progress: () => progress,
    percent: () => Math.round(progress * 100),
    /** Null until the reader's place is known. */
    minutesLeft: () => (minutes === null ? null : Math.max(0, Math.ceil(minutes * (1 - progress)))),
    move(to: number, minutesInAll: number) {
      progress = to;
      minutes = minutesInAll;
      for (const tell of listeners) tell();
    },
    subscribe(tell: VoidFunction) {
      listeners.add(tell);
      return () => {
        listeners.delete(tell);
      };
    },
  };
}
type Reading = ReturnType<typeof createReading>;

function Percent({ reading }: { reading: Reading }) {
  return useSyncExternalStore(reading.subscribe, reading.percent, () => 0);
}

function TimeLeft({ reading, before = "" }: { reading: Reading; before?: string }) {
  const minutes = useSyncExternalStore(reading.subscribe, reading.minutesLeft, () => null);
  if (minutes === null) return null;
  return before + (minutes === 0 ? "Finished" : `About ${formatMinutes(minutes)} left`);
}

/**
 * The last of these whose top has passed a line. They come in the order they have
 * on the page, so asking a few of them is enough.
 */
function lastAbove(list: readonly HTMLElement[], line: number): HTMLElement | undefined {
  let from = 0;
  let to = list.length;
  while (from < to) {
    const middle = Math.floor((from + to) / 2);
    if (list[middle].getBoundingClientRect().top <= line) from = middle + 1;
    else to = middle;
  }
  return list[from - 1];
}

type NavClick = (e: ReactMouseEvent<HTMLAnchorElement>, id: string) => void;

/** One part in the nav, with its sub-headings while it's being read. Only the parts that change draw again. */
const NavEntry = memo(function NavEntry({
  item,
  rgb,
  isActive,
  activeSubId,
  subs,
  onNavClick,
}: {
  item: GuidePart;
  rgb: string;
  isActive: boolean;
  activeSubId: string;
  subs: readonly SubHeading[] | undefined;
  onNavClick: NavClick;
}) {
  return (
    <li data-nav-id={item.id} style={{ "--row": rgb } as CSSProperties}>
      <a
        href={`#${item.id}`}
        aria-current={isActive ? "location" : undefined}
        onClick={(e) => onNavClick(e, item.id)}
        className={styles.link}
      >
        <b aria-hidden={item.number ? undefined : true}>{partMark(item)}</b>
        {item.label}
      </a>
      {isActive && subs && subs.length > 0 && (
        <ul role="list" className={styles.subs}>
          {subs.map((sub) => (
            <li key={sub.id}>
              <a
                href={`#${sub.id}`}
                onClick={(e) => onNavClick(e, sub.id)}
                data-active={sub.id === activeSubId || undefined}
              >
                {sub.title}
              </a>
            </li>
          ))}
        </ul>
      )}
    </li>
  );
});

/** Stay this long with a sub-heading and it becomes the place to pick up at. */
const DWELL_MS = 6000;

export function GuideNav({
  items,
  title,
  promptCount,
}: {
  items: readonly GuidePart[];
  title: string;
  /** Shown on the prompt library buttons (the page's PromptBlock count). */
  promptCount: number;
}) {
  const [activeId, setActiveId] = useState("");
  const [activeSubId, setActiveSubId] = useState("");
  const [subheadings, setSubheadings] = useState<Record<string, SubHeading[]>>({});
  const [reading] = useState(createReading);
  const [sheetOpen, setSheetOpen] = useState(false);
  const [libraryOpen, setLibraryOpen] = useState(false);
  const [libraryPrompts, setLibraryPrompts] = useState<LibraryPrompt[]>([]);
  const isComplete = useContext(PartsShownContext) >= items.length;
  const reducedMotion = useReducedMotion();
  const path = usePathname();
  const listRef = useRef<HTMLOListElement>(null);
  const bars = useRef(new Set<HTMLElement>());
  const rings = useRef(new Set<SVGCircleElement>());

  // Progress bars are painted directly (transform only) so scrolling never
  // re-renders the nav; the callback ref paints a newly mounted bar at once.
  const registerBar = useCallback((el: HTMLElement | null) => {
    if (!el) return;
    const set = bars.current;
    set.add(el);
    el.style.transform = `scaleX(${reading.progress()})`;
    return () => {
      set.delete(el);
    };
  }, [reading]);

  // The desktop progress dial: a circle drawn with pathLength=1, so the
  // remaining fraction is exactly its dash offset.
  const registerRing = useCallback((el: SVGCircleElement | null) => {
    if (!el) return;
    const set = rings.current;
    set.add(el);
    el.style.strokeDashoffset = String(1 - reading.progress());
    return () => {
      set.delete(el);
    };
  }, [reading]);

  // The library reads the prompts from the page when it opens, so it always
  // matches what is rendered (and costs nothing until someone asks for it).
  // Asked for before every part is there, it opens when they are.
  const isLibraryDue = useRef(false);
  const openLibrary = useCallback(() => {
    isLibraryDue.current = !isComplete;
    if (!isComplete) return;
    setLibraryPrompts(collectGuidePrompts());
    setLibraryOpen(true);
  }, [isComplete]);

  useEffect(() => {
    const article = document.querySelector<HTMLElement>("[data-guide-article]");
    const sections = items
      .map((item) => document.getElementById(item.id))
      .filter((el): el is HTMLElement => el !== null);
    if (!article || sections.length === 0) return;

    const headings = Array.from(article.querySelectorAll<HTMLElement>("[data-guide-subsection]"));
    const headingSection = new Map<HTMLElement, string>();
    const bySection: Record<string, SubHeading[]> = {};
    for (const heading of headings) {
      const section = heading.closest<HTMLElement>("section[id]");
      if (!section) continue;
      headingSection.set(heading, section.id);
      (bySection[section.id] ??= []).push({
        id: heading.id,
        title: heading.dataset.guideSubsection ?? heading.textContent ?? "",
      });
    }
    const minutes = items.reduce((sum, item) => sum + readingMinutes(item.words), 0);

    let frame = 0;
    const update = () => {
      frame = 0;
      const viewport = window.innerHeight;
      const line = Math.min(viewport * 0.3, 220);

      const current = lastAbove(sections, line)?.id ?? "";
      const heading = lastAbove(headings, line);
      const currentSub = heading && headingSection.get(heading) === current ? heading.id : "";

      const rect = article.getBoundingClientRect();
      const travel = rect.height - viewport;
      const progress = travel > 0 ? Math.min(1, Math.max(0, -rect.top / travel)) : 0;
      for (const bar of bars.current) bar.style.transform = `scaleX(${progress})`;
      for (const ring of rings.current) ring.style.strokeDashoffset = String(1 - progress);

      setActiveId(current);
      setActiveSubId(currentSub);
      reading.move(progress, minutes);
    };
    const schedule = () => {
      if (!frame) frame = requestAnimationFrame(update);
    };

    frame = requestAnimationFrame(() => {
      setSubheadings(bySection);
      update();
      if (isLibraryDue.current) openLibrary();
    });
    window.addEventListener("scroll", schedule, { passive: true });
    window.addEventListener("resize", schedule, { passive: true });
    return () => {
      cancelAnimationFrame(frame);
      window.removeEventListener("scroll", schedule);
      window.removeEventListener("resize", schedule);
    };
  }, [items, reading, isComplete, openLibrary]);

  // Passing by doesn't count as reading: a scroll back to the cover would
  // otherwise leave the reader's place at part 1.
  useEffect(() => {
    if (!activeId) return;
    const timer = window.setTimeout(() => {
      safeSetItem(placeKey(path), JSON.stringify({ part: activeId, at: activeSubId || activeId } satisfies Place));
    }, DWELL_MS);
    return () => window.clearTimeout(timer);
  }, [activeId, activeSubId, path]);

  /** Brings an entry to the middle of the phone rail. False where the list isn't one. */
  const centerInRail = useCallback((entry: HTMLElement) => {
    const list = listRef.current;
    if (!list || list.scrollWidth <= list.clientWidth + 1) return false;
    const left = entry.offsetLeft - list.clientWidth / 2 + entry.offsetWidth / 2;
    list.scrollTo({ left: Math.max(0, left), behavior: reducedMotion ? "auto" : "smooth" });
    return true;
  }, [reducedMotion]);

  // Keep the current entry visible inside the list itself: sideways on the
  // phone rail, vertically in the desktop sidebar. Never scrolls the page.
  useEffect(() => {
    const list = listRef.current;
    if (!list || !activeId) return;
    const entry = list.querySelector<HTMLElement>(`[data-nav-id="${activeId}"]`);
    if (!entry || centerInRail(entry)) return;
    if (list.scrollHeight > list.clientHeight + 1) {
      const top = entry.offsetTop;
      if (top < list.scrollTop + 24 || top + 48 > list.scrollTop + list.clientHeight) {
        list.scrollTo({ top: Math.max(0, top - 24), behavior: reducedMotion ? "auto" : "smooth" });
      }
    }
  }, [activeId, activeSubId, centerInRail, reducedMotion]);

  // Browsers leave a focused link where it is when half of it shows. Not for a
  // finger or a mouse, which would lose the entry it's pressing. Safari drops a
  // smooth scroll that starts during the focus event, hence the next frame.
  const onRailFocus = (e: ReactFocusEvent<HTMLOListElement>) => {
    const entry = e.target.matches(":focus-visible") && e.target.closest<HTMLElement>("[data-nav-id]");
    if (entry) requestAnimationFrame(() => centerInRail(entry));
  };

  const jumpTo = useCallback((id: string) => jumpToGuideTarget(id, !reducedMotion), [reducedMotion]);

  useEffect(() => {
    window.addEventListener(OPEN_PROMPT_LIBRARY_EVENT, openLibrary);
    return () => window.removeEventListener(OPEN_PROMPT_LIBRARY_EVENT, openLibrary);
  }, [openLibrary]);

  const onLibraryJump = (id: string) => {
    setLibraryOpen(false);
    // Let the dialog close (and hand focus back) before scrolling.
    requestAnimationFrame(() => requestAnimationFrame(() => jumpTo(id)));
  };

  const onNavClick = useCallback<NavClick>((e, id) => {
    // Keep native new-tab/window behavior and respect an earlier handler.
    if (!isPlainLeftClick(e)) return;
    if (jumpTo(id)) e.preventDefault();
  }, [jumpTo]);

  const onSheetClick = (e: ReactMouseEvent<HTMLAnchorElement>, id: string) => {
    if (!isPlainLeftClick(e)) return;
    e.preventDefault();
    setSheetOpen(false);
    // Let the sheet release its scroll lock before scrolling the page.
    requestAnimationFrame(() => requestAnimationFrame(() => {
      // Its part may still be on the way, see GuideArticle.
      if (!jumpTo(id)) window.location.hash = id;
    }));
  };

  const activeItem = items.find((item) => item.id === activeId);
  const ringId = useId();

  return (
    <>
      <nav aria-label="On this page" className={styles.nav}>
        {/* On wide screens: how far you are, the guide's name and the time left */}
        <div className={styles.navTop}>
          <div className={styles.ring}>
            <svg viewBox="0 0 56 56" aria-hidden="true">
              <defs>
                <linearGradient id={ringId} x1="0" y1="0" x2="1" y2="1">
                  <stop offset="0" stopColor="#19dfe8" />
                  <stop offset="0.5" stopColor="#a05cff" />
                  <stop offset="1" stopColor="#ffb04a" />
                </linearGradient>
              </defs>
              <circle cx="28" cy="28" r="25" fill="none" stroke="rgb(255 255 255 / 0.13)" strokeWidth="4" />
              <circle
                ref={registerRing}
                cx="28"
                cy="28"
                r="25"
                fill="none"
                stroke={`url(#${ringId})`}
                strokeWidth="4"
                pathLength={1}
                strokeDasharray="1"
                strokeDashoffset="1"
              />
            </svg>
            <span>
              <Percent reading={reading} />%
            </span>
          </div>
          <div>
            <p>{title}</p>
            <p>
              <TimeLeft reading={reading} />
            </p>
          </div>
        </div>

        <div className={styles.navRow}>
          <ol ref={listRef} role="list" className={styles.rail} onFocus={onRailFocus}>
            {items.map((item, i) => (
              <NavEntry
                key={item.id}
                item={item}
                rgb={spectrumRgb(i / (items.length - 1))}
                isActive={item.id === activeId}
                activeSubId={item.id === activeId ? activeSubId : ""}
                subs={subheadings[item.id]}
                onNavClick={onNavClick}
              />
            ))}
          </ol>

          <button
            type="button"
            onClick={() => setSheetOpen(true)}
            aria-label="Open contents"
            aria-haspopup="dialog"
            className={styles.sheetButton}
          >
            <ListTree aria-hidden="true" />
          </button>
        </div>

        <div className={styles.navFoot}>
          <button type="button" onClick={openLibrary} aria-haspopup="dialog">
            <SquareTerminal aria-hidden="true" />
            Prompt library
            <small>{promptCount}</small>
          </button>
          <a href="#main-content">
            <ArrowUp aria-hidden="true" />
            Back to top
          </a>
        </div>

        {/* On phones: how far you are, along the bottom edge of the bar */}
        <div aria-hidden="true" className={styles.progress}>
          <span ref={registerBar} />
        </div>
      </nav>

      <BottomSheet
        open={sheetOpen}
        onClose={() => setSheetOpen(false)}
        title={`${title}: contents`}
        className={styles.sheet}
      >
        <div className={styles.sheetTop}>
          <strong>Contents</strong>
          <div aria-hidden="true" className={styles.progress}>
            <span ref={registerBar} />
          </div>
          <p>
            {activeItem ? `You’re in “${activeItem.label}”. ` : "Not started yet. "}
            <TimeLeft reading={reading} />
          </p>
        </div>
        <button
          type="button"
          aria-haspopup="dialog"
          onClick={() => {
            setSheetOpen(false);
            requestAnimationFrame(() => requestAnimationFrame(openLibrary));
          }}
          className={styles.library}
          style={{ marginTop: 0 }}
        >
          <SquareTerminal aria-hidden="true" />
          <span>
            <b>Prompt library</b>
            {promptCount} prompts to search and copy
          </span>
          <ArrowRight aria-hidden="true" />
        </button>
        <ol role="list" className={styles.sheetList}>
          {items.map((item, i) => {
            const isActive = item.id === activeId;
            const subs = subheadings[item.id] ?? [];
            return (
              <li key={item.id} style={partRow(i, items.length)}>
                <a
                  href={`#${item.id}`}
                  aria-current={isActive ? "location" : undefined}
                  onClick={(e) => onSheetClick(e, item.id)}
                  className={styles.link}
                >
                  <b aria-hidden={item.number ? undefined : true}>{partMark(item)}</b>
                  {item.label}
                  <small>{readingMinutes(item.words)} min</small>
                </a>
                {isActive && subs.length > 0 && (
                  <ul role="list" className={styles.sheetSubs}>
                    {subs.map((sub) => (
                      <li key={sub.id}>
                        <a
                          href={`#${sub.id}`}
                          onClick={(e) => onSheetClick(e, sub.id)}
                          data-active={sub.id === activeSubId || undefined}
                        >
                          {sub.title}
                        </a>
                      </li>
                    ))}
                  </ul>
                )}
              </li>
            );
          })}
        </ol>
      </BottomSheet>

      <PromptLibrary
        open={libraryOpen}
        prompts={libraryPrompts}
        outline={items}
        onClose={() => setLibraryOpen(false)}
        onJump={onLibraryJump}
      />
    </>
  );
}
