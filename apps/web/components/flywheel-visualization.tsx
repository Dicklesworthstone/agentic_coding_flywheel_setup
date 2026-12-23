"use client";

import { ArrowRight, Check, ChevronLeft, ChevronRight, Copy, Plus, Star } from "lucide-react";
import dynamic from "next/dynamic";
import Link from "next/link";
import {
  type CSSProperties,
  Fragment,
  type ReactNode,
  useEffect,
  useId,
  useLayoutEffect,
  useMemo,
  useRef,
  useState,
} from "react";
import home from "@/components/home/home.module.css";
import type { WheelState } from "@/components/home/wheel-stage";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { cn, copyTextToClipboard } from "@/lib/utils";
import styles from "./flywheel.module.css";

/** The interactive parts of /flywheel. The page itself is app/flywheel/page.tsx. */

// A failed download leaves the poster up. Safari also fails it for a visitor
// who moves on before it has finished, so it isn't worth an error.
const FlywheelDial = dynamic(() => import("./flywheel-dial").catch(() => ({ default: () => null })), { ssr: false });

const outside = { target: "_blank", rel: "noopener noreferrer" } as const;
const vars = (values: Record<`--${string}`, string | number>) => values as CSSProperties;

export interface MapTool {
  id: string;
  short: string;
  name: string;
  tagline: string;
  hex: string;
  /** Core tools ride the wheel's inner track. */
  core: boolean;
  /** The tools it plugs into, and what for. */
  links: { id: string; text: string }[];
  /** Ids of tools that plug into it without being named above. */
  incoming: string[];
  /** Its page on this site, if it has one. */
  page: string | null;
  repo: string;
  stars: number;
  install: string;
}

/** Text with `code` in it. */
export function Rich({ children }: { children: string }): ReactNode {
  return children.split("`").map((part, i) =>
    i % 2 ? (
      <code key={i} className={styles.code}>
        {part}
      </code>
    ) : (
      <Fragment key={i}>{part}</Fragment>
    ),
  );
}

export function CopyButton({ text, label, className }: { text: string; label: string; className?: string }) {
  const [result, setResult] = useState<"copied" | "failed" | null>(null);
  useEffect(() => {
    if (!result) return;
    const timer = setTimeout(() => setResult(null), result === "copied" ? 2000 : 5000);
    return () => clearTimeout(timer);
  }, [result]);

  return (
    <button
      type="button"
      className={className}
      onClick={async () => setResult((await copyTextToClipboard(text)) ? "copied" : "failed")}
    >
      {result === "copied" ? <Check className="size-4" aria-hidden="true" /> : <Copy className="size-4" aria-hidden="true" />}
      <span role="status">{result === "copied" ? "Copied" : result === "failed" ? "Your browser blocked the copy" : label}</span>
    </button>
  );
}

/* ------------------------------------------------------------------------ Map */

/** The wheel, and the panel that says what the tool at its mark plugs into. */
export function FlywheelMap({ tools, first, children }: { tools: MapTool[]; first: string; children: ReactNode }) {
  const [activeId, setActiveId] = useState(first);
  const [wheel, setWheel] = useState<WheelState>("off");
  const [said, setSaid] = useState("");
  const panelRef = useRef<HTMLDivElement>(null);
  const nameRef = useRef<HTMLHeadingElement>(null);
  const countId = useId();

  const byId = useMemo(() => new Map(tools.map((tool) => [tool.id, tool])), [tools]);
  const dialTools = useMemo(() => tools.map((tool) => ({ ...tool, links: tool.links.map((link) => link.id) })), [tools]);
  const byName = useMemo(() => [...tools].sort((a, b) => a.short.localeCompare(b.short)), [tools]);
  const at = Math.max(tools.findIndex((tool) => tool.id === activeId), 0);
  const active = tools[at];
  const hexOf = (id: string) => byId.get(id)?.hex ?? "#fff";
  const shortOf = (id: string) => byId.get(id)?.short ?? id;

  // A turning wheel goes past several tools; only the one it stops on is announced.
  useEffect(() => {
    if (active.id === first && !said) return;
    const timer = setTimeout(() => setSaid(`${active.short}, ${active.name}`), 500);
    return () => clearTimeout(timer);
  }, [active, first, said]);

  const step = (by: number) => setActiveId(tools[(at + by + tools.length) % tools.length].id);

  // The pressed button goes away with the tool it belonged to, so focus moves
  // to the new tool's name.
  const follow = (id: string) => {
    setActiveId(id);
    const panel = panelRef.current;
    if (panel && panel.getBoundingClientRect().top < 72) panel.scrollIntoView({ block: "start" });
    nameRef.current?.focus({ preventScroll: true });
  };

  return (
    <section className={styles.map} aria-label="What each tool plugs into">
      <div className={cn(home.gutter, styles.grid)}>
        {children}

        <div className={styles.slot}>
          <div aria-hidden="true" className={cn(styles.poster, wheel !== "off" && styles.gone)}>
            <span />
          </div>
          {/* The panel works without the wheel, so a driver error leaves the
              poster up instead of taking the page down. */}
          <ErrorBoundary fallback={<></>}>
            <FlywheelDial
              className={cn("transition-opacity duration-1000", wheel === "off" ? "opacity-0" : "opacity-100", wheel === "spinning" && styles.spins)}
              tools={dialTools}
              activeId={active.id}
              panel={panelRef}
              onSelect={setActiveId}
              onState={setWheel}
            />
          </ErrorBoundary>
        </div>

        <div ref={panelRef} className={cn(styles.panel, "scroll-mt-20")} style={vars({ "--c": active.hex })}>
          <div className={styles.picker}>
            <button type="button" aria-label="Previous tool" onClick={() => step(-1)}>
              <ChevronLeft className="size-5" aria-hidden="true" />
            </button>
            <select aria-label="Choose a tool" value={active.id} onChange={(event) => setActiveId(event.target.value)}>
              {byName.map((tool) => (
                <option key={tool.id} value={tool.id}>
                  {tool.short}: {tool.name}
                </option>
              ))}
            </select>
            <button type="button" aria-label="Next tool" onClick={() => step(1)}>
              <ChevronRight className="size-5" aria-hidden="true" />
            </button>
          </div>
          <p role="status" className="sr-only">
            {said}
          </p>

          <h2 ref={nameRef} tabIndex={-1} className={styles.name}>
            <b>{active.short}</b>
            <small>{active.name}</small>
          </h2>
          <div key={active.id} className={styles.swap}>
            <p className={styles.tagline}>{active.tagline}</p>

            <h3 id={countId} className={styles.count}>
              Plugs into {active.links.length} {active.links.length === 1 ? "tool" : "tools"}
            </h3>
            <ul aria-labelledby={countId} className={styles.links}>
              {active.links.map((link) => (
                <li key={link.id}>
                  <button type="button" onClick={() => follow(link.id)} style={vars({ "--l": hexOf(link.id) })}>
                    <b>{shortOf(link.id)}</b>
                    <span>{link.text}</span>
                  </button>
                </li>
              ))}
            </ul>

            {active.incoming.length > 0 && (
              <>
                <h3 className={styles.count}>{active.incoming.length === 1 ? "And this one plugs into it" : `And ${active.incoming.length} more plug into it`}</h3>
                <div className={styles.pills}>
                  {active.incoming.map((id) => (
                    <button key={id} type="button" onClick={() => follow(id)} style={vars({ "--l": hexOf(id) })}>
                      {shortOf(id)}
                    </button>
                  ))}
                </div>
              </>
            )}

            <div className={styles.actions}>
              {active.page && (
                <Link href={active.page} className={styles.main}>
                  Learn {active.short}
                  <ArrowRight className="size-4" aria-hidden="true" />
                </Link>
              )}
              <a href={active.repo} {...outside}>
                GitHub
                <Star className="size-4 fill-current" style={{ color: "#ffd166" }} aria-hidden="true" />
                <span>
                  {active.stars.toLocaleString("en")}
                  <span className="sr-only"> stars</span>
                </span>
              </a>
              <CopyButton text={active.install} label="Copy install command" />
            </div>
          </div>
        </div>
      </div>
    </section>
  );
}

/* ---------------------------------------------------------------------- Relay */

export interface RelayLeg {
  id: string;
  title: string;
  description: string;
  steps: { short: string; hex: string; action: string; result: string }[];
  outcome: string;
  timeframe: string;
}

/**
 * Workflows as a relay race. On a phone each one opens under its own heading;
 * on a wide screen the headings line up on the left and the open one fills the
 * right.
 */
export function FlywheelRelay({ legs }: { legs: RelayLeg[] }) {
  const [open, setOpen] = useState(0);
  const pressed = useRef<{ button: HTMLElement; top: number } | null>(null);
  const id = useId();

  // Closing a long one above would pull the pressed heading off the screen.
  useLayoutEffect(() => {
    if (!pressed.current) return;
    const { button, top } = pressed.current;
    pressed.current = null;
    window.scrollBy({ top: button.getBoundingClientRect().top - top, behavior: "instant" });
  }, [open]);

  return (
    <div className={styles.relay} style={vars({ "--legs": legs.length })}>
      {legs.map((leg, i) => (
        <div key={leg.id} className={styles.leg}>
          <h3>
            <button
              type="button"
              aria-expanded={open === i}
              aria-controls={`${id}-${leg.id}`}
              onClick={(event) => {
                const button = event.currentTarget;
                pressed.current = { button, top: button.getBoundingClientRect().top };
                // Beside the list there is always one open; under it, a second press closes it.
                const beside = window.matchMedia("(min-width: 1024px)").matches;
                setOpen(open === i && !beside ? -1 : i);
              }}
            >
              {leg.title}
              <Plus className="lg:hidden" aria-hidden="true" />
              <ArrowRight className="max-lg:hidden" aria-hidden="true" />
            </button>
          </h3>
          <div id={`${id}-${leg.id}`} hidden={open !== i} className={styles.run}>
            <p>{leg.description}</p>
            <ol className={styles.steps}>
              {leg.steps.map((step, s) => (
                <li key={s} style={vars({ "--c": step.hex, "--next": leg.steps[s + 1]?.hex ?? step.hex, "--i": s })}>
                  <span className={styles.runner}>{step.short}</span>
                  <div>
                    <p>
                      <Rich>{step.action}</Rich>
                    </p>
                    <p>{step.result}</p>
                  </div>
                </li>
              ))}
            </ol>
            <p className={styles.finish}>
              <b>{leg.outcome}</b>
              <span>{leg.timeframe}</span>
            </p>
          </div>
        </div>
      ))}
    </div>
  );
}
