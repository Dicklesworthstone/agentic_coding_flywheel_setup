"use client";

import { BatteryFull, Cpu, Volume2, Wifi } from "lucide-react";
import dynamic from "next/dynamic";
import { type CSSProperties, type ReactNode, useEffect, useReducer, useRef, useState } from "react";
import type { WheelState } from "@/components/home/wheel-stage";
import { ErrorBoundary } from "@/components/ui/error-boundary";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { cn } from "@/lib/utils";
import styles from "./omarchy.module.css";

// A failed download leaves the poster up, as it does for the home page's wheel.
const Wallpaper = dynamic(() => import("./wallpaper").catch(() => ({ default: () => null })), { ssr: false });

/**
 * A desktop that installs the flywheel on itself. The first window runs the
 * installer, whose messages are the real ones. The rest open after it and share
 * the screen the way Hyprland tiles it, and each one gives the wallpaper a push.
 */

/* --------------------------------------------------------------------- Windows */

const TITLES = {
  installer: "the installer",
  ntm: "ntm",
  br: "br",
  btop: "btop",
  ubs: "ubs",
} as const;
type WindowId = keyof typeof TITLES;

interface Rect {
  x: number;
  y: number;
  w: number;
  h: number;
}

/** Hyprland's dwindle layout, in percent: each new window takes half of the last one's room, along its longer side. */
function dwindle(count: number, ratio: number): Rect[] {
  const tiles: Rect[] = [];
  let rest: Rect = { x: 0, y: 0, w: 100, h: 100 };
  for (let left = count; left > 1; left--) {
    const { x, y, w, h } = rest;
    if (w * ratio > h) {
      tiles.push({ x, y, w: w / 2, h });
      rest = { x: x + w / 2, y, w: w / 2, h };
    } else {
      tiles.push({ x, y, w, h: h / 2 });
      rest = { x, y: y + h / 2, w, h: h / 2 };
    }
  }
  return [...tiles, rest];
}

/* ---------------------------------------------------------------------- Script */

type Tone = "step" | "note" | "good" | "ask";
type Beat =
  /** Typed at the prompt, a few letters at a time. */
  | { type: string }
  | { say: string; tone: Tone; wait?: number }
  | { open: Exclude<WindowId, "installer">; wait?: number };

const SCRIPT: readonly Beat[] = [
  { type: "curl -fsSL https://agent-flywheel.com/install | bash" },
  { say: "    → OS: Omarchy (Omarchy/Arch family)", tone: "note", wait: 500 },
  { say: "Proceed with ACFS install? (mode=vibe) [y/N] y", tone: "ask", wait: 700 },
  { say: "[0/9] Checking base dependencies...", tone: "step", wait: 650 },
  { say: "[1/9] Normalizing user account...", tone: "step" },
  { say: "[2/9] Setting up filesystem...", tone: "step" },
  { say: "[3/9] Setting up shell...", tone: "step" },
  { say: "    → Arch-family detected; skipping Oh My Zsh/Powerlevel10k entirely", tone: "note", wait: 350 },
  { say: "[4/9] Installing CLI tools...", tone: "step", wait: 900 },
  { say: "    → Installing required pacman packages", tone: "note" },
  { say: "[5/9] Installing language runtimes...", tone: "step", wait: 600 },
  { say: "[6/9] Installing coding agents...", tone: "step", wait: 500 },
  { say: "[7/9] Installing cloud & database tools...", tone: "step", wait: 500 },
  { say: "[8/9] Installing Agent Flywheel stack...", tone: "step", wait: 500 },
  { say: "✓ Agent Flywheel stack installed", tone: "good", wait: 800 },
  { say: "[9/9] Finalizing installation...", tone: "step", wait: 300 },
  { type: "ntm spawn notes --cc=2 --cod=1 --agy=1" },
  { open: "ntm", wait: 500 },
  { open: "br", wait: 1100 },
  { open: "ubs", wait: 1000 },
  { open: "btop", wait: 1000 },
];

const LETTERS = 3;
const LETTERS_MS = 42;
const LINE_MS = 240;
/** Once the script is over, the windows go on working at this pace. */
const WORK_MS = 2100;

interface Session {
  /** Beats played. Beyond the script's end, how long the agents have been at it. */
  at: number;
  /** Letters typed of the beat that's being typed. */
  typed: number;
  /** The windows in tile order; the first has the biggest tile. */
  order: WindowId[];
  active: WindowId;
}

type Action = { do: "play"; small: boolean } | { do: "finish"; small: boolean } | { do: "swap" | "focus"; id: WindowId };

const START: Session = { at: 0, typed: 0, order: ["installer"], active: "installer" };

function play(session: Session, small: boolean): Session {
  const beat = SCRIPT[session.at];
  if (beat && "type" in beat && session.typed < beat.type.length) return { ...session, typed: session.typed + LETTERS };
  const next = { ...session, at: session.at + 1, typed: 0 };
  // A phone has room for four.
  if (!beat || !("open" in beat) || (small && beat.open === "ubs")) return next;
  return { ...next, order: [...session.order, beat.open], active: beat.open };
}

function reduce(session: Session, action: Action): Session {
  switch (action.do) {
    case "play":
      return play(session, action.small);
    case "finish": {
      let done = session;
      while (done.at < SCRIPT.length) done = play(done, action.small);
      return done;
    }
    case "focus":
      return session.active === action.id ? session : { ...session, active: action.id };
    case "swap": {
      const [first] = session.order;
      const order = session.order.map((id) => (id === first ? action.id : id === action.id ? first : id));
      return { ...session, order, active: action.id };
    }
  }
}

/* --------------------------------------------------------------------- Contents */

const BEADS = ["Notes schema", "Sign in", "Notes API", "Note list", "Search", "End-to-end tests"];
const AGENTS = [
  { pane: "cc_1", hex: "#ffb04a" },
  { pane: "cc_2", hex: "#c084fc" },
  { pane: "cod_1", hex: "#34d399" },
] as const;
const beadId = (index: number) => `bd-${12 + index * 2}`;
/** Beats it takes them to finish all six, look at the result for a moment, and start over. */
const SHIFT = BEADS.length + 3;

function Prompt({ children, waiting }: { children?: ReactNode; waiting?: boolean }) {
  return (
    <p className={styles.typed}>
      <b>❯</b> {children}
      {waiting && <i />}
    </p>
  );
}

function Installer({ at, typed }: { at: number; typed: number }) {
  const beat = SCRIPT[at];
  return (
    <>
      {SCRIPT.slice(0, at).map((said, i) => {
        if ("type" in said) return <Prompt key={i}>{said.type}</Prompt>;
        if (!("say" in said)) return null;
        const step = /^(\[\d\/9\]) (.*)$/.exec(said.say);
        return (
          <p key={i} data-tone={said.tone}>
            {step ? (
              <>
                <b>{step[1]}</b> {step[2]}
              </>
            ) : (
              said.say
            )}
          </p>
        );
      })}
      {beat && "type" in beat ? <Prompt waiting>{beat.type.slice(0, typed)}</Prompt> : at >= SCRIPT.length && <Prompt waiting />}
    </>
  );
}

function Ntm({ done }: { done: number }) {
  return (
    <>
      <Prompt>ntm status notes</Prompt>
      <ul className={styles.agents}>
        {AGENTS.map(({ pane, hex }, i) => {
          const bead = done + i;
          return (
            <li key={pane} style={{ "--l": hex } as CSSProperties} data-idle={bead < BEADS.length ? undefined : ""}>
              <b>{pane}</b>
              {bead < BEADS.length ? (
                <>
                  <span>{beadId(bead)} </span>
                  {BEADS[bead]}
                </>
              ) : (
                "idle"
              )}
            </li>
          );
        })}
        <li style={{ "--l": "#22d3ee" } as CSSProperties}>
          <b>agy_1</b>
          {done ? (
            <>
              <span>reviewing </span>
              {beadId(done - 1)}
            </>
          ) : (
            "reading"
          )}
        </li>
      </ul>
    </>
  );
}

function Br({ done }: { done: number }) {
  return (
    <>
      <Prompt>br list</Prompt>
      <ul className={styles.beads}>
        {BEADS.map((bead, i) => (
          <li key={bead} data-state={i < done ? "done" : i < done + AGENTS.length ? "doing" : undefined}>
            <i />
            <span>{beadId(i)}</span> {bead}
          </li>
        ))}
      </ul>
    </>
  );
}

function Ubs({ done }: { done: number }) {
  return (
    <>
      <Prompt>ubs auth/</Prompt>
      {done < 3 ? <p data-tone="bad">session.ts:42 handle never closed</p> : <p data-tone="good">✓ 0 critical</p>}
      <p data-tone="note">{done < 3 ? "1 critical" : "Safe to commit"}</p>
    </>
  );
}

/** Heights of btop's bars and how long each takes to rise and fall, spread out so that no two keep time. */
const BARS = Array.from({ length: 18 }, (_, i) => ({
  low: 0.16 + ((i * 7) % 5) * 0.05,
  high: 0.5 + ((i * 11) % 9) * 0.055,
  seconds: 1.3 + ((i * 5) % 7) * 0.21,
}));

function Btop() {
  return (
    <>
      <p className={styles.gauge}>
        <b>btop</b> <span>rustc ×4</span>
      </p>
      <div className={styles.bars}>
        {BARS.map(({ low, high, seconds }, i) => (
          <i key={i} style={{ "--low": low, "--high": high, "--at": i / (BARS.length - 1), animationDuration: `${seconds}s` } as CSSProperties} />
        ))}
      </div>
    </>
  );
}

/* ------------------------------------------------------------------------- Bar */

function Clock() {
  const [now, setNow] = useState<string>();
  useEffect(() => {
    const show = () => {
      const date = new Date();
      setNow(`${date.toLocaleDateString("en-US", { weekday: "long" })} ${date.toLocaleTimeString("en-GB", { hour: "2-digit", minute: "2-digit" })}`);
    };
    show();
    const timer = setInterval(show, 5000);
    return () => clearInterval(timer);
  }, []);
  return <span className={styles.clock}>{now}</span>;
}

/* --------------------------------------------------------------------- Desktop */

/** Turns the desktop a little towards the pointer, and rests once it's there. */
function useTilt(still: boolean) {
  const area = useRef<HTMLDivElement>(null);
  const desk = useRef<HTMLDivElement>(null);
  useEffect(() => {
    const root = area.current?.closest("section");
    if (!root || still || !window.matchMedia("(hover: hover) and (min-width: 1024px)").matches) return;
    const controller = new AbortController();
    const to = { x: 0, y: 0 };
    const at = { x: 0, y: 0 };
    let frame = 0;
    let last = 0;
    const move = (now: number) => {
      const ease = 1 - Math.exp(-6 * Math.min((now - last) / 1000, 0.05));
      last = now;
      at.x += (to.x - at.x) * ease;
      at.y += (to.y - at.y) * ease;
      if (desk.current) desk.current.style.transform = `rotateX(${at.x.toFixed(2)}deg) rotateY(${at.y.toFixed(2)}deg)`;
      frame = Math.abs(to.x - at.x) + Math.abs(to.y - at.y) > 0.02 ? requestAnimationFrame(move) : 0;
    };
    const aim = (x: number, y: number) => {
      to.x = x;
      to.y = y;
      if (frame) return;
      last = performance.now();
      frame = requestAnimationFrame(move);
    };
    root.addEventListener(
      "pointermove",
      (event) => {
        if (event.pointerType !== "mouse") return;
        aim((0.5 - event.clientY / window.innerHeight) * 7, (event.clientX / window.innerWidth - 0.5) * 11);
      },
      { signal: controller.signal, passive: true },
    );
    root.addEventListener("pointerleave", () => aim(0, 0), { signal: controller.signal });
    return () => {
      controller.abort();
      cancelAnimationFrame(frame);
    };
  }, [still]);
  return { area, desk };
}

export function Desktop({ className }: { className?: string }) {
  const still = useReducedMotion();
  const { area, desk } = useTilt(still);
  const [session, dispatch] = useReducer(reduce, START);
  const [ratio, setRatio] = useState(1.5);
  const [visible, setVisible] = useState(false);
  const [workspace, setWorkspace] = useState(1);
  const [wheel, setWheel] = useState<WheelState>("off");
  const push = useRef(0);
  const { at, typed, order, active } = session;
  const small = ratio < 1;

  // Plays only while somebody can see it.
  useEffect(() => {
    const node = area.current;
    if (!node) return;
    let inView = false;
    const update = () => setVisible(inView && document.visibilityState === "visible");
    const seen = new IntersectionObserver((entries) => {
      inView = entries[entries.length - 1].isIntersecting;
      update();
    });
    const sized = new ResizeObserver(() => setRatio(node.clientWidth / Math.max(node.clientHeight, 1)));
    seen.observe(node);
    sized.observe(node);
    document.addEventListener("visibilitychange", update);
    return () => {
      seen.disconnect();
      sized.disconnect();
      document.removeEventListener("visibilitychange", update);
    };
  }, [area]);

  useEffect(() => {
    if (!visible) return;
    if (still) {
      dispatch({ do: "finish", small });
      return;
    }
    const beat = SCRIPT[at];
    const wait = !beat ? WORK_MS : "type" in beat ? (typed ? LETTERS_MS : 650) : (beat.wait ?? LINE_MS);
    const timer = setTimeout(() => dispatch({ do: "play", small }), wait);
    return () => clearTimeout(timer);
  }, [visible, still, at, typed, small]);

  useEffect(() => {
    if (order.length > 1) push.current += 2.2;
  }, [order.length]);

  const shift = Math.max(at - SCRIPT.length, 0) % SHIFT;
  const done = Math.min(still ? 3 : shift, BEADS.length);
  const tiles = dwindle(order.length, ratio);
  const contents: Record<WindowId, ReactNode> = {
    installer: <Installer at={at} typed={typed} />,
    ntm: <Ntm done={done} />,
    br: <Br done={done} />,
    ubs: <Ubs done={done} />,
    btop: <Btop />,
  };

  return (
    <div className={cn(styles.stage, className)} role="group" aria-label="A simulated Omarchy desktop">
      <p className="sr-only">
        A terminal runs the installer, with the messages it prints on Omarchy. Four agents then start on
        a small project, in windows that tile themselves next to it.
      </p>
      <div className={styles.tilt}>
        <div ref={desk} className={styles.desk}>
          <div className={styles.back} />
          <div ref={area} className={styles.screen}>
            <div aria-hidden="true" className={cn(styles.poster, wheel !== "off" && styles.posterGone)} />
            <ErrorBoundary fallback={<></>}>
              <Wallpaper
                className={cn(
                  "absolute inset-0 transition-opacity duration-1000",
                  wheel === "off" ? "opacity-0" : "opacity-100",
                  wheel === "spinning" && "cursor-grab data-[grabbing]:cursor-grabbing",
                )}
                push={push}
                onState={setWheel}
              />
            </ErrorBoundary>
            <p className={styles.hint} data-shown={workspace === 2 || undefined} aria-hidden={workspace !== 2}>
              Only the wallpaper on this one. {wheel === "spinning" && "Give it a spin."}
            </p>
          </div>

          <div className={styles.bar}>
            <div className={styles.workspaces}>
              {[1, 2].map((number) => (
                <button
                  key={number}
                  type="button"
                  aria-label={`Workspace ${number}`}
                  aria-pressed={workspace === number}
                  onClick={() => setWorkspace(number)}
                >
                  {number}
                </button>
              ))}
            </div>
            <Clock />
            <span aria-hidden="true" className={styles.tray}>
              <Wifi />
              <Volume2 />
              <Cpu />
              <BatteryFull />
            </span>
          </div>

          <div className={styles.tiles} data-away={workspace === 2 || undefined} inert={workspace === 2}>
            {/* In a fixed order, so that a window keeps its place in the page while it changes tiles. */}
            {(Object.keys(TITLES) as WindowId[]).map((id) => {
              const tile = tiles[order.indexOf(id)];
              if (!tile) return null;
              const isBig = order[0] === id;
              return (
                <div
                  key={id}
                  className={styles.window}
                  data-active={active === id || undefined}
                  style={{ "--x": tile.x, "--y": tile.y, "--w": tile.w, "--h": tile.h } as CSSProperties}
                  onPointerEnter={(event) => event.pointerType === "mouse" && dispatch({ do: "focus", id })}
                >
                  <span aria-hidden="true" className={styles.ring}>
                    <i />
                  </span>
                  <div aria-hidden="true" className={cn(styles.content, id === "installer" && styles.scroll, "select-none")}>
                    <div>{contents[id]}</div>
                  </div>
                  {order.length > 1 && (
                    <button
                      type="button"
                      aria-label={`Put ${TITLES[id]} in the big tile`}
                      aria-pressed={isBig}
                      onFocus={() => dispatch({ do: "focus", id })}
                      onClick={() => dispatch({ do: "swap", id })}
                    />
                  )}
                </div>
              );
            })}
          </div>

          {!still && order.length > 1 && (
            <p key={order.length} aria-hidden="true" className={cn(styles.osd, "select-none")}>
              <kbd>Super</kbd>
              <kbd>Return</kbd>
            </p>
          )}
        </div>
      </div>
      <p className={styles.caption}>
        Simulated, with the installer&apos;s real messages.{" "}
        <span className={cn(order.length < 2 && "invisible")}>Click a window to swap it into the big tile.</span>
      </p>
    </div>
  );
}
