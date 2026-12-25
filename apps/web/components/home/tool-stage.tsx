"use client";

import { ArrowUpRight, Check, KeyRound, Search } from "lucide-react";
import { type CSSProperties, type PointerEvent, type ReactNode, useEffect, useRef } from "react";
import { PageLink } from "@/components/page-link";
import { cn } from "@/lib/utils";
import styles from "./tool-stage.module.css";
import { toolHex, type WheelToolName } from "./wheel-tools";

/**
 * Ten tiles that each act out what their tool does. Every loop is plain CSS,
 * runs only while its tile is on screen, and rests on its finished frame, so
 * reduced motion shows the outcome rather than a blank stage.
 */

const vars = (values: Record<`--${string}`, string | number>) => values as CSSProperties;

/** When each @keyframes makes its last movement, from 0 to 1: many loops share one, and all of them start again with their tile. */
const lastMoves = new Map<string, number>();

/** How far into its tile's cycle a loop makes its last movement, in milliseconds. */
function lastMove({ animationName, effect }: CSSAnimation): number {
  if (!(effect instanceof KeyframeEffect)) return Infinity;
  let at = lastMoves.get(animationName);
  if (at === undefined) {
    const frames = effect.getKeyframes().map((frame) => ({
      at: frame.computedOffset,
      look: JSON.stringify({ ...frame, offset: 0, computedOffset: 0, easing: "" }),
    }));
    let last = frames.length - 1;
    while (last > 0 && frames[last].look === frames[last - 1].look) last--;
    at = frames[last]?.at ?? 1;
    lastMoves.set(animationName, at);
  }
  const { delay = 0, duration } = effect.getTiming();
  return delay + at * Number(duration);
}

/**
 * Plays a tile's loops until it's told to stop. They all move for a while and
 * then hold still until the next time round. The browser would go on drawing
 * every frame of that, so they're paused for as long as nothing moves.
 */
function play(tile: HTMLElement): VoidFunction {
  tile.toggleAttribute("data-live", true);
  const loops = tile.getAnimations({ subtree: true }).filter((one) => one instanceof CSSAnimation);
  const cycle = Number(loops[0]?.effect?.getTiming().duration);
  const still = Math.max(...loops.map(lastMove));
  const isInStep = loops.every((loop) => loop.effect?.getTiming().duration === cycle);
  let timer: ReturnType<typeof setTimeout> | undefined;

  const now = () => Number(document.timeline.currentTime);
  const began = now();
  const hold = () => {
    // This may run late, so it's only for a tile that's still now and for a while yet.
    const at = (now() - began) % cycle;
    if (at < still + 50 || at > cycle - 200) {
      timer = setTimeout(hold, (still + 60 - at + cycle) % cycle);
      return;
    }
    const starts = loops.map((loop) => Number(loop.startTime));
    tile.toggleAttribute("data-still", true);
    // Going on a little early leaves time to be ready for the next movement.
    timer = setTimeout(() => {
      tile.toggleAttribute("data-still", false);
      loops.forEach((loop, i) => {
        // As if it had never stopped. (Asking for its state applies the line above first.)
        if (loop.playState === "running") loop.startTime = starts[i];
      });
      timer = setTimeout(hold, still + 160);
    }, cycle - at - 100);
  };
  if (isInStep && still < cycle - 400) hold();

  return () => {
    clearTimeout(timer);
    tile.toggleAttribute("data-live", false);
    tile.toggleAttribute("data-still", false);
  };
}

function Tile({
  name,
  slug,
  title,
  blurb,
  span,
  children,
}: {
  name: WheelToolName;
  slug: string;
  title: string;
  blurb: string;
  span: string;
  children: ReactNode;
}) {
  const ref = useRef<HTMLAnchorElement>(null);
  useEffect(() => {
    const node = ref.current;
    if (!node) return;
    let stop: VoidFunction | undefined;
    const observer = new IntersectionObserver(
      (entries) => {
        const { isIntersecting } = entries[entries.length - 1];
        if (isIntersecting === !!stop) return;
        stop?.();
        stop = isIntersecting ? play(node) : undefined;
      },
      { threshold: 0.3 },
    );
    observer.observe(node);
    return () => {
      observer.disconnect();
      stop?.();
    };
  }, []);

  return (
    <PageLink
      ref={ref}
      href={`/learn/tools/${slug}`}
      ahead="at-rest"
      className={cn(styles.tile, span)}
      style={vars({ "--c": toolHex(name) })}
    >
      <div aria-hidden="true" className={styles.demo}>
        {children}
      </div>
      <div className={styles.words}>
        <h3>
          {name}
          <ArrowUpRight className={styles.go} aria-hidden="true" />
        </h3>
        <p className="font-semibold text-white">{title}</p>
        <p className="mt-1 text-slate-300">{blurb}</p>
      </div>
    </PageLink>
  );
}

function Guard() {
  return (
    <div className={styles.guard}>
      <p className={styles.typed}>
        <span className="text-slate-500">$ </span>rm -rf ~/projects
      </p>
      <p className={styles.stamp}>Blocked</p>
      <p className={styles.after}>Nothing was deleted.</p>
    </div>
  );
}

function Mail() {
  const notes = [
    { from: "BlueLake", hex: "#ffb04a", text: "I'm taking auth/. Stay clear." },
    { from: "GreenCastle", hex: "#34d399", text: "Got it. I'm on the API." },
    { from: "BlueLake", hex: "#ffb04a", text: "Auth is in. Rebase when ready." },
  ];
  return (
    <ul className={styles.notes}>
      {notes.map((note, i) => (
        <li key={note.text} style={vars({ "--a": note.hex, "--i": i })} className={i % 2 ? styles.right : undefined}>
          <b>{note.from}</b>
          {note.text}
        </li>
      ))}
    </ul>
  );
}

const NODES = [
  { x: 34, y: 100 }, { x: 116, y: 44 }, { x: 116, y: 156 }, { x: 204, y: 24 }, { x: 204, y: 100 },
  { x: 204, y: 176 }, { x: 292, y: 60 }, { x: 292, y: 140 }, { x: 368, y: 100 },
] as const;
const EDGES = [[0, 1], [0, 2], [1, 3], [1, 4], [2, 4], [2, 5], [3, 6], [4, 6], [4, 7], [5, 7], [6, 8], [7, 8]] as const;
const HOT_NODES = [0, 1, 4, 7, 8];

function Graph() {
  return (
    <svg viewBox="0 0 402 200" className={styles.graph}>
      {EDGES.map(([a, b]) => {
        const at = HOT_NODES.indexOf(a);
        const hot = at >= 0 && HOT_NODES[at + 1] === b;
        const mid = (NODES[a].x + NODES[b].x) / 2;
        return (
          <path
            key={`${a}-${b}`}
            d={`M${NODES[a].x} ${NODES[a].y}C${mid} ${NODES[a].y} ${mid} ${NODES[b].y} ${NODES[b].x} ${NODES[b].y}`}
            pathLength={1}
            className={hot ? styles.hotEdge : styles.edge}
            style={vars({ "--i": at })}
          />
        );
      })}
      {NODES.map((node, i) => {
        const at = HOT_NODES.indexOf(i);
        return (
          <circle
            key={`${node.x}-${node.y}`}
            cx={node.x}
            cy={node.y}
            r={at >= 0 ? 13 : 9}
            className={at >= 0 ? styles.hotNode : styles.node}
            style={vars({ "--i": at })}
          />
        );
      })}
    </svg>
  );
}

function Scan() {
  const code = [
    "async function read(path) {",
    "  const file = await open(path);",
    "  const text = await file.text();",
    "  return parse(text);",
    "}",
  ];
  return (
    <div className={styles.scan}>
      {code.map((line, i) => (
        <p key={line} className={i === 1 ? styles.bug : undefined}>
          <span>{i + 1}</span>
          {line}
        </p>
      ))}
      <i />
      <b className={styles.found}>file handle never closed</b>
    </div>
  );
}

function Recall() {
  const hits = [
    { who: "Claude Code", hex: "#ffb04a", text: "fixed the auth error by refreshing" },
    { who: "Codex", hex: "#34d399", text: "auth error comes from clock skew" },
    { who: "Antigravity", hex: "#6f9bff", text: "added a test for the auth error" },
  ];
  return (
    <div className={styles.recall}>
      <p>
        <Search className="size-4 shrink-0" />
        <span className={styles.typed}>auth error</span>
      </p>
      {hits.map((hit, i) => {
        const [before, after] = hit.text.split("auth error");
        return (
          <div key={hit.who} style={vars({ "--i": i, "--a": hit.hex })}>
            <b>{hit.who}</b>
            <span>
              {before}
              <mark>auth error</mark>
              {after}
            </span>
          </div>
        );
      })}
    </div>
  );
}

function TwoKeys() {
  return (
    <div className={styles.keys}>
      <code>git reset --hard</code>
      <div>
        <span style={vars({ "--i": 0 })}>
          <KeyRound />
        </span>
        <span style={vars({ "--i": 1 })}>
          <KeyRound />
        </span>
      </div>
      <b>
        <Check className="size-4" /> Both agreed
      </b>
    </div>
  );
}

function Memory() {
  const rules = ["Run db tests one at a time", "Never mock the clock", "Migrations need a rollback"];
  return (
    <ul className={styles.memory}>
      {rules.map((rule, i) => (
        <li key={rule} style={vars({ "--i": i })}>
          <i />
          {rule}
        </li>
      ))}
    </ul>
  );
}

function Panes() {
  const panes = [
    { who: "cc", hex: "#ffb04a" },
    { who: "cc", hex: "#ffb04a" },
    { who: "cod", hex: "#34d399" },
    { who: "agy", hex: "#22d3ee" },
  ];
  return (
    <div className={styles.panes}>
      <p className={styles.typed}>
        <span className="text-slate-500">$ </span>ntm spawn app --cc=2 --cod=1 --agy=1
      </p>
      <div>
        {panes.map((pane, i) => (
          <span key={i} style={vars({ "--i": i, "--a": pane.hex })}>
            <b>{pane.who}</b>
            <i />
            <i />
            <i />
          </span>
        ))}
      </div>
    </div>
  );
}

function Accounts() {
  return (
    <div className={styles.accounts}>
      <p>
        account 1<span><i /></span>
      </p>
      <p>
        account 2<span><i /></span>
      </p>
    </div>
  );
}

function Repos() {
  return (
    <div className={styles.repos}>
      {Array.from({ length: 28 }, (_, i) => (
        <i key={i} style={vars({ "--i": (i * 11) % 28 })} />
      ))}
    </div>
  );
}

/** How far a tile's light spreads: the 26rem gradient in the stylesheet fades out at 70%. */
const LIGHT_REACH = 300;

export function ToolStage() {
  // Each tile's light follows the pointer. Once a frame at most, all reads
  // before any writes, and only for tiles close enough to catch the light.
  const frame = useRef(0);
  useEffect(() => () => cancelAnimationFrame(frame.current), []);
  const onPointerMove = (event: PointerEvent<HTMLDivElement>) => {
    if (frame.current || event.pointerType === "touch") return;
    const { currentTarget: grid, clientX, clientY } = event;
    frame.current = requestAnimationFrame(() => {
      frame.current = 0;
      const near = Array.from(grid.children as HTMLCollectionOf<HTMLElement>)
        .map((tile) => ({ tile, box: tile.getBoundingClientRect() }))
        .filter(({ box }) =>
          clientX > box.left - LIGHT_REACH && clientX < box.right + LIGHT_REACH &&
          clientY > box.top - LIGHT_REACH && clientY < box.bottom + LIGHT_REACH);
      for (const { tile, box } of near) {
        tile.style.setProperty("--x", `${Math.round(clientX - box.left)}px`);
        tile.style.setProperty("--y", `${Math.round(clientY - box.top)}px`);
      }
    });
  };

  return (
    <div className={styles.grid} onPointerMove={onPointerMove}>
      <Tile name="DCG" slug="dcg" span={styles.w7} title="Stops the command you'd regret" blurb="Destructive Command Guard checks every shell command before an agent can run it.">
        <Guard />
      </Tile>
      <Tile name="Mail" slug="agent-mail" span={styles.w5} title="Agents that talk to each other" blurb="Agent Mail gives them inboxes and file reservations, so nobody overwrites anybody.">
        <Mail />
      </Tile>
      <Tile name="BV" slug="beads" span={styles.w5} title="Knows what to do next" blurb="Beads Viewer finds the task that unblocks the most work, and agents pick it up.">
        <Graph />
      </Tile>
      <Tile name="UBS" slug="ubs" span={styles.w7} title="Finds the bug before you do" blurb="Ultimate Bug Scanner sweeps every change for leaks, races and unhandled errors.">
        <Scan />
      </Tile>
      <Tile name="CASS" slug="cass" span={styles.w4} title="Searches every past session" blurb="Whichever agent solved it last time, the answer is one search away.">
        <Recall />
      </Tile>
      <Tile name="SLB" slug="slb" span={styles.w4} title="Two keys for the risky stuff" blurb="Dangerous commands wait until a second agent signs off.">
        <TwoKeys />
      </Tile>
      <Tile name="CM" slug="cm" span={styles.w4} title="Remembers what it learned" blurb="Lessons from old sessions become rules for the next one.">
        <Memory />
      </Tile>
      <Tile name="NTM" slug="ntm" span={styles.w6} title="Launches the whole crew" blurb="Named Tmux Manager opens a pane per agent and lets you talk to all of them at once.">
        <Panes />
      </Tile>
      <Tile name="CAAM" slug="caam" span={styles.w3} title="Swaps accounts instantly" blurb="Hit a limit, switch logins, keep going.">
        <Accounts />
      </Tile>
      <Tile name="RU" slug="ru" span={styles.w3} title="Every repo, up to date" blurb="Repo Updater syncs all of them in one go.">
        <Repos />
      </Tile>
    </div>
  );
}
