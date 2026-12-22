"use client";

import { useEffect, useRef, useState } from "react";
import { useReducedMotion } from "@/components/motion";
import styles from "./swarm-session.module.css";

/**
 * A crew at work, played from one script: four agents in four panes, the task
 * list they share, and the messages they send each other. The project and
 * everything in it is invented, and the caption says so.
 */

const AGENTS = [
  { name: "BlueLake", cli: "Claude Code", hex: "#ffb04a" },
  { name: "GreenCastle", cli: "Codex", hex: "#34d399" },
  { name: "RedStone", cli: "Antigravity", hex: "#22d3ee" },
  { name: "SilverPond", cli: "Claude Code", hex: "#c084fc" },
] as const;

const BEADS = [
  { id: "bd-12", title: "Notes schema" },
  { id: "bd-14", title: "Sign in" },
  { id: "bd-17", title: "Notes API" },
  { id: "bd-19", title: "Note list" },
  { id: "bd-21", title: "Search" },
  { id: "bd-22", title: "End-to-end tests" },
] as const;

type BeadId = (typeof BEADS)[number]["id"];
type Tone = "run" | "ok" | "bad" | "edit" | "say";
type Beat =
  | { pane: number; tone: Tone; text: string }
  | { bead: BeadId; to: "doing" | "done" }
  | { mail: string; from: number; to: number };

const SCRIPT: readonly Beat[] = [
  { bead: "bd-12", to: "doing" },
  { pane: 0, tone: "say", text: "Claimed bd-12" },
  { bead: "bd-14", to: "doing" },
  { pane: 1, tone: "say", text: "Claimed bd-14" },
  { pane: 0, tone: "edit", text: "db/schema.ts  +84" },
  { pane: 2, tone: "say", text: "Reading the plan, section 4" },
  { pane: 3, tone: "say", text: "Reviewing recent commits" },
  { pane: 1, tone: "edit", text: "auth/session.ts  +132" },
  { pane: 0, tone: "run", text: "bun test db" },
  { pane: 0, tone: "ok", text: "18 tests passed" },
  { bead: "bd-12", to: "done" },
  { bead: "bd-17", to: "doing" },
  { pane: 0, tone: "say", text: "Claimed bd-17" },
  { mail: "Schema is in. notes.cursor is indexed.", from: 0, to: 2 },
  { bead: "bd-19", to: "doing" },
  { pane: 2, tone: "say", text: "Claimed bd-19" },
  { pane: 3, tone: "run", text: "ubs auth/" },
  { pane: 3, tone: "bad", text: "session.ts:42 handle never closed" },
  { pane: 2, tone: "edit", text: "ui/NoteList.tsx  +96" },
  { mail: "Found a leak in session.ts, line 42.", from: 3, to: 1 },
  { pane: 1, tone: "edit", text: "auth/session.ts  +3 -1" },
  { pane: 0, tone: "edit", text: "api/notes.ts  +118" },
  { pane: 1, tone: "ok", text: "31 tests passed" },
  { bead: "bd-14", to: "done" },
  { mail: "Fixed, with a test. Thanks.", from: 1, to: 3 },
  { pane: 3, tone: "ok", text: "ubs: 0 critical" },
  { bead: "bd-21", to: "doing" },
  { pane: 1, tone: "say", text: "Claimed bd-21" },
  { pane: 2, tone: "ok", text: "12 tests passed" },
  { bead: "bd-19", to: "done" },
  { pane: 0, tone: "ok", text: "27 tests passed" },
  { bead: "bd-17", to: "done" },
  { mail: "API is live: { items, nextCursor }", from: 0, to: 1 },
  { bead: "bd-22", to: "doing" },
  { pane: 2, tone: "say", text: "Claimed bd-22" },
  { pane: 1, tone: "edit", text: "search/index.ts  +141" },
  { pane: 2, tone: "run", text: "playwright test" },
  { pane: 1, tone: "ok", text: "22 tests passed" },
  { bead: "bd-21", to: "done" },
  { pane: 2, tone: "ok", text: "9 journeys passed" },
  { bead: "bd-22", to: "done" },
  { mail: "Everything is green. Pushing.", from: 3, to: 0 },
  { pane: 3, tone: "run", text: "git push" },
  { pane: 3, tone: "ok", text: "main is up to date" },
];

/** Where the script opens, so the first paint already shows a busy crew. */
const START = 21;
const BEAT_MS = 720;
const HOLD_BEATS = 7;
const MARK: Record<Tone, string> = { run: "$", ok: "✔", bad: "✘", edit: "±", say: "›" };

function useScript() {
  const root = useRef<HTMLDivElement>(null);
  const still = useReducedMotion();
  const [step, setStep] = useState(START);
  const [visible, setVisible] = useState(false);

  useEffect(() => {
    const node = root.current;
    if (!node) return;
    let inView = false;
    const update = () => setVisible(inView && document.visibilityState === "visible");
    const observer = new IntersectionObserver((entries) => {
      inView = entries[entries.length - 1].isIntersecting;
      update();
    });
    observer.observe(node);
    document.addEventListener("visibilitychange", update);
    return () => {
      observer.disconnect();
      document.removeEventListener("visibilitychange", update);
    };
  }, []);

  const playing = visible && !still;
  useEffect(() => {
    if (!playing) return;
    const timer = setInterval(() => {
      setStep((value) => (value >= SCRIPT.length + HOLD_BEATS ? 5 : value + 1));
    }, BEAT_MS);
    return () => clearInterval(timer);
  }, [playing]);

  return { root, step: still ? SCRIPT.length : step };
}

export function SwarmSession() {
  const { root, step } = useScript();
  const played = SCRIPT.slice(0, step);

  const lines = AGENTS.map((_, pane) =>
    played.flatMap((beat, at) => ("pane" in beat && beat.pane === pane ? [{ ...beat, at }] : [])),
  );
  const states = new Map<BeadId, "doing" | "done">();
  for (const beat of played) if ("bead" in beat) states.set(beat.bead, beat.to);
  const done = [...states.values()].filter((state) => state === "done").length;
  const mail = played.flatMap((beat, at) => ("mail" in beat ? [{ ...beat, at }] : [])).slice(-2);

  return (
    <figure className={styles.stage}>
      <div ref={root} className={styles.window}>
        <div className={styles.bar}>
          <span aria-hidden="true" className="flex gap-2">
            <i className="size-3 rounded-full bg-[#ff5f57]" />
            <i className="size-3 rounded-full bg-[#febc2e]" />
            <i className="size-3 rounded-full bg-[#28c840]" />
          </span>
          <span className="truncate text-slate-300">
            ubuntu@vps<span className="max-sm:hidden"> · ntm attach notes</span>
          </span>
          <span className="tabular-nums text-slate-300">
            <b className="text-emerald-400">{done}</b>/{BEADS.length} done
          </span>
        </div>

        <div className={styles.body} aria-hidden="true">
          <div className={styles.panes}>
            {AGENTS.map((agent, pane) => {
              const recent = lines[pane].slice(-6);
              return (
                <div key={agent.name} className={styles.pane} style={{ "--agent": agent.hex } as React.CSSProperties}>
                  <p className="mb-2 flex items-center gap-2">
                    <span className={styles.beacon} />
                    <b style={{ color: agent.hex }}>{agent.name}</b>
                    <span className="truncate text-slate-400">{agent.cli}</span>
                  </p>
                  <ul className={styles.lines}>
                    {recent.map((line) => (
                      <li key={line.at} data-tone={line.tone}>
                        <span>{MARK[line.tone]}</span>
                        {line.text}
                      </li>
                    ))}
                  </ul>
                </div>
              );
            })}
          </div>

          <div className={styles.rail}>
            <p className="mb-3 font-bold text-white">Beads</p>
            <ul className="space-y-2">
              {BEADS.map((bead) => {
                const state = states.get(bead.id);
                return (
                  <li key={bead.id} className={styles.bead} data-state={state ?? "open"}>
                    <i />
                    <span className="text-slate-400">{bead.id}</span>
                    <span className="truncate">{bead.title}</span>
                  </li>
                );
              })}
            </ul>
            <p className="mb-3 mt-6 font-bold text-white">Agent Mail</p>
            <ul className="space-y-2.5">
              {mail.map((message) => (
                <li key={message.at} className={styles.mail} style={{ "--agent": AGENTS[message.from].hex } as React.CSSProperties}>
                  <p>
                    <b style={{ color: AGENTS[message.from].hex }}>{AGENTS[message.from].name}</b>
                    <span className="text-slate-400"> → {AGENTS[message.to].name}</span>
                  </p>
                  <p className="text-slate-200">{message.mail}</p>
                </li>
              ))}
            </ul>
          </div>
        </div>
      </div>
      <figcaption className="relative mx-auto mt-8 max-w-2xl text-center text-base leading-relaxed text-slate-200 sm:text-lg">
        Four agents, one project. Each claims a task, reserves its files, and messages the others
        when something changes. <span className="text-slate-400">Simulated session.</span>
      </figcaption>
    </figure>
  );
}
