"use client";

import { Check, Pause, Play, RotateCcw, Skull, StepForward } from "lucide-react";
import { useCallback, useEffect, useRef, useState } from "react";
import { useInView } from "@/components/motion";
import { useReducedMotion } from "@/lib/hooks/useReducedMotion";
import { Action, Exhibit, lit, round, Stack, vars } from "./exhibit";
import styles from "./crash-recovery.module.css";

const AGENT_NAMES = ["ScarletCave", "BlueLake", "CoralBadger", "JadePeak", "AmberFox", "IvoryOwl"];
const BEAD_TITLES = [
  "Upload pipeline",
  "Search index",
  "Admin dashboard",
  "Auth model",
  "E2E tests",
  "API layer",
  "Export wizard",
  "Notification system",
];
const number = (bead: number) => 101 + bead;
const inFull = (bead: number) => `br-${number(bead)}: ${BEAD_TITLES[bead]}`;
const TICK_MS = 200;
const colourOf = (agent: number) => lit(agent / (AGENT_NAMES.length - 1));

interface SimAgent {
  name: string;
  isAlive: boolean;
  bead: number | null;
  progress: number;
  /** Ticks left of the flash after finishing a bead. */
  flash: number;
}

interface SimBead {
  id: number;
  status: "unclaimed" | "in_progress" | "completed" | "orphaned";
  holder: string | null;
}

interface SimState {
  agents: SimAgent[];
  beads: SimBead[];
  log: string[];
  killed: number;
  recovered: number;
  completed: number;
}

function createInitialState(): SimState {
  return {
    agents: AGENT_NAMES.map((name, i) => ({
      name,
      isAlive: true,
      bead: i,
      // Spread out without chance, because the server's page and the browser's
      // both begin here. Chance comes in with the first tick.
      progress: 10 + ((i * 17) % 40),
      flash: 0,
    })),
    beads: BEAD_TITLES.map((_, id) => ({
      id,
      status: id < AGENT_NAMES.length ? "in_progress" : "unclaimed",
      holder: AGENT_NAMES[id] ?? null,
    })),
    log: ["Swarm started. All agents are working."],
    killed: 0,
    recovered: 0,
    completed: 0,
  };
}

/** The state one tick later. */
function tick(state: SimState): SimState {
  const agents = state.agents.map((agent) => ({ ...agent, flash: Math.max(0, agent.flash - 1) }));
  const beads = state.beads.map((bead) => ({ ...bead }));
  const log = [...state.log];
  let { recovered, completed } = state;

  const claim = (agent: SimAgent, bead: SimBead) => {
    const isOrphan = bead.status === "orphaned";
    bead.status = "in_progress";
    bead.holder = agent.name;
    agent.bead = bead.id;
    agent.progress = isOrphan ? 20 : 0;
    if (isOrphan) recovered++;
    log.unshift(`${agent.name} ${isOrphan ? "recovered orphaned" : "claimed"} ${inFull(bead.id)}.`);
  };

  // 1. What a crashed agent held is orphaned.
  for (const bead of beads) {
    if (bead.status === "in_progress" && !agents.some((agent) => agent.isAlive && agent.name === bead.holder)) bead.status = "orphaned";
  }

  // 2. Everyone else gets on with theirs, and an agent that's done claims the next open bead.
  for (const agent of agents) {
    if (agent.isAlive && agent.bead !== null) agent.progress = Math.min(100, agent.progress + Math.random() * 4 + 1);
  }
  for (const agent of agents) {
    if (!agent.isAlive || agent.bead === null || agent.progress < 100) continue;
    const done = beads[agent.bead];
    done.status = "completed";
    done.holder = null;
    completed++;
    agent.flash = 3;
    log.unshift(`${agent.name} completed ${inFull(done.id)}.`);
    agent.bead = null;
    agent.progress = 0;
    const next = beads.find((bead) => bead.status === "unclaimed");
    if (next) claim(agent, next);
  }

  // 3. Whoever has nothing to do takes an orphaned bead first.
  for (const agent of agents) {
    if (!agent.isAlive || agent.bead !== null) continue;
    const next = beads.find((bead) => bead.status === "orphaned") ?? beads.find((bead) => bead.status === "unclaimed");
    if (next) claim(agent, next);
  }

  return { agents, beads, log: log.slice(0, 5), killed: state.killed, recovered, completed };
}

/** At most as many as there are agents. */
const several = (count: number, what: string) => `${["no", "one", "two", "three", "four", "five", "six"][count]} ${what}${count === 1 ? "" : "s"}`;
const sentence = (words: string) => words[0].toUpperCase() + words.slice(1);

const ALL_KILLED = (
  <p>
    All six agents are gone. In a real swarm you would start replacements with <code>ntm add PROJECT --cc=1</code>, and they
    would pick up the orphaned beads. Press Reset swarm to try again.
  </p>
);

export function CrashRecoveryViz() {
  const ref = useRef<HTMLDivElement>(null);
  const isInView = useInView(ref);
  const isStill = useReducedMotion();
  const [state, setState] = useState(createInitialState);
  const [selected, setSelected] = useState<string | null>(null);
  const [isPaused, setIsPaused] = useState(false);

  const { agents, beads, log, killed, recovered, completed } = state;
  // One more tick after the last crash still has to mark its bead orphaned.
  const hasWork = completed < beads.length && (agents.some((agent) => agent.isAlive) || beads.some((bead) => bead.status === "in_progress"));
  const isRunning = isInView && !isStill && !isPaused && hasWork;

  useEffect(() => {
    if (!isRunning) return;
    const interval = window.setInterval(() => setState(tick), TICK_MS);
    return () => window.clearInterval(interval);
  }, [isRunning]);

  // A first tap only asks. Without a second one it's forgotten.
  useEffect(() => {
    if (!selected) return;
    const timer = window.setTimeout(() => setSelected(null), 2500);
    return () => window.clearTimeout(timer);
  }, [selected]);

  /** One simulated second at once. */
  const advance = useCallback(() => {
    setState((before) => {
      let next = before;
      for (let elapsed = 0; elapsed < 1000; elapsed += TICK_MS) next = tick(next);
      return next;
    });
  }, []);

  const kill = (name: string) => {
    if ("ontouchstart" in window && selected !== name) {
      setSelected(name);
      return;
    }
    setSelected(null);
    setState((before) =>
      before.agents.some((agent) => agent.name === name && agent.isAlive)
        ? {
            ...before,
            agents: before.agents.map((agent) => (agent.name === name ? { ...agent, isAlive: false, bead: null, progress: 0, flash: 0 } : agent)),
            log: [`${name} crashed. Its bead is still marked in_progress.`, ...before.log].slice(0, 5),
            killed: before.killed + 1,
          }
        : before,
    );
  };

  const alive = agents.filter((agent) => agent.isAlive).length;
  const orphaned = beads.filter((bead) => bead.status === "orphaned").length;

  return (
    <Exhibit
      ref={ref}
      label="Fungible Agent Crash Recovery"
      title="Kill an agent. Its work goes on."
      intro="Pick an agent to crash it, then watch another one take over the bead it left behind."
      controls={
        <>
          {!isStill && (
            <Action
              icon={isPaused ? Play : Pause}
              aria-label={isPaused ? "Resume simulation" : "Pause simulation"}
              onClick={() => setIsPaused((is) => !is)}
              disabled={!hasWork}
            >
              {isPaused ? "Resume" : "Pause"}
            </Action>
          )}
          <Action icon={StepForward} aria-label="Step +1s: advance simulation by one second" onClick={advance} disabled={!hasWork || (!isStill && !isPaused)}>
            Step +1s
          </Action>
          <Action
            icon={RotateCcw}
            onClick={() => {
              setState(createInitialState());
              setSelected(null);
            }}
          >
            Reset swarm
          </Action>
        </>
      }
    >
      <div className={styles.stage}>
        <div className={styles.agents}>
          {agents.map((agent, i) => (
            <div
              key={agent.name}
              data-dead={agent.isAlive ? undefined : ""}
              data-flash={agent.flash ? "" : undefined}
              data-asked={selected === agent.name ? "" : undefined}
              className={styles.agent}
              style={colourOf(i)}
            >
              <div
                className={styles.ring}
                {...(agent.bead !== null && {
                  role: "progressbar",
                  "aria-label": `${agent.name} progress`,
                  "aria-valuemin": 0,
                  "aria-valuemax": 100,
                  "aria-valuenow": Math.floor(agent.progress),
                })}
              >
                <svg viewBox="0 0 100 100" aria-hidden="true">
                  <circle cx="50" cy="50" r="44" />
                  <circle cx="50" cy="50" r="44" pathLength="100" strokeDasharray="100" strokeDashoffset={round(100 - agent.progress)} />
                </svg>
                {!agent.isAlive && <Skull aria-hidden="true" />}
              </div>
              <button
                type="button"
                onClick={() => kill(agent.name)}
                disabled={!agent.isAlive}
                aria-label={agent.isAlive ? `Kill agent ${agent.name}` : `Agent ${agent.name} is crashed`}
              >
                <b>{agent.name}</b>
                <span>{!agent.isAlive ? "Crashed" : agent.bead === null ? "Idle, looking for work" : BEAD_TITLES[agent.bead]}</span>
                {agent.isAlive && <span>{selected === agent.name ? "Tap again to kill" : "Click to kill"}</span>}
              </button>
            </div>
          ))}
        </div>
        {/* Each bead is in its own place below, or in the ring of the agent that works on it. */}
        <div aria-hidden="true" className={styles.beads}>
          {beads.map((bead, i) => {
            const holder = bead.status === "in_progress" ? agents.findIndex((agent) => agent.isAlive && agent.bead === bead.id) : -1;
            const isLost = bead.status === "orphaned" || (bead.status === "in_progress" && holder < 0);
            return (
              <div key={bead.id} style={vars({ "--i": i })} className={styles.slot}>
                <span
                  data-is={holder >= 0 ? "held" : isLost ? "orphaned" : bead.status}
                  className={styles.bead}
                  style={{ ...(holder >= 0 && colourOf(holder)), ...vars({ "--agent": holder, "--column": holder % 3, "--row": Math.floor(holder / 3) }) }}
                >
                  {number(bead.id)}
                  {bead.status === "completed" && <Check />}
                </span>
              </div>
            );
          })}
        </div>
      </div>

      <div className={styles.tally}>
        <p>
          Alive: <b>{alive}/{agents.length}</b>
        </p>
        <p>
          Killed: <b>{killed}</b>
        </p>
        <p data-is="orphaned">
          Orphaned: <b>{orphaned}</b>
        </p>
        <p>
          Recovered: <b>{recovered}</b>
        </p>
        <p data-is="completed">
          Completed: <b>{completed}</b>
        </p>
      </div>

      <div className={styles.after}>
        {/* The second one is the longest it gets. It only keeps the room. */}
        <Stack shown={0} className={styles.takeaway}>
          {[
            alive === 0 ? (
              ALL_KILLED
            ) : (
              <p key="now">
                {killed === 0
                  ? "Every agent is fungible: any agent can take any bead. Kill one and another agent picks up the bead it left behind."
                  : sentence(
                      recovered > 0
                        ? `${several(killed, "agent")} killed, ${several(recovered, "bead")} recovered. The remaining agents keep working, and no single agent is a point of failure.`
                        : orphaned > 0
                          ? `${several(killed, "agent")} killed, and ${several(orphaned, "orphaned bead")} waiting for recovery. Watch the next idle agent take over.`
                          : `${several(killed, "agent")} killed. The next idle agent will pick up the orphaned bead; no coordinator has to reassign it.`,
                    )}
              </p>
            ),
            ALL_KILLED,
          ]}
        </Stack>
        <div role="log" aria-live="polite" aria-label="What just happened" className={styles.log}>
          {log.map((entry) => (
            <p key={entry} data-bad={entry.includes("crashed") ? "" : undefined}>
              {entry}
            </p>
          ))}
        </div>
      </div>
    </Exhibit>
  );
}
