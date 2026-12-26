"use client";

import { useState } from "react";
import { spectrumRgb } from "@/lib/utils";
import styles from "./agent-mail.module.css";
import { Choices, Exhibit, round, Scrubber, Stack, vars, WRONG } from "./exhibit";

/** What each agent works on, and whose work its message is about. */
const AGENTS = [
  { on: "UI", tells: 2 },
  { on: "DB", tells: 2 },
  { on: "API", tells: 3 },
  { on: "Tests", tells: 0 },
  { on: "Auth", tells: 1 },
  { on: "Search", tells: 1 },
  { on: "Docs", tells: 4 },
  { on: "Jobs", tells: 5 },
  { on: "Email", tells: 7 },
  { on: "Admin", tells: 6 },
] as const;
const FEWEST = 4;

const MODES = [
  { name: "Broadcast", rgb: WRONG },
  { name: "Agent Mail", rgb: spectrumRgb(0) },
];

const cos = (i: number, count: number) => Math.cos((i / count) * 2 * Math.PI - Math.PI / 2);
const sin = (i: number, count: number) => Math.sin((i / count) * 2 * Math.PI - Math.PI / 2);
/** Percent of the picture. */
const RADIUS = 34;

export function AgentMailViz() {
  const [mode, setMode] = useState(1);
  const [count, setCount] = useState(6);
  const isBroadcast = mode === 0;
  const at = (i: number) => ({ x: round(50 + cos(i, count) * RADIUS), y: round(50 + sin(i, count) * RADIUS) });

  const agents = AGENTS.slice(0, count);
  const messages = agents.flatMap((agent, from) =>
    isBroadcast ? agents.flatMap((_, to) => (to === from ? [] : [{ from, to }])) : [{ from, to: agent.tells as number }],
  );

  return (
    <Exhibit
      title="One round of messages"
      intro="Every agent has one thing to say. See who has to read it, and what happens as the swarm grows."
      controls={<Choices label="How messages are sent" options={MODES} chosen={mode} onChoose={setMode} />}
    >
      <div className="grid items-center gap-x-16 gap-y-6 lg:grid-cols-2">
        <div aria-hidden="true" className={styles.ring} style={vars({ "--c": MODES[mode].rgb })}>
          <svg viewBox="0 0 100 100">
            {messages
              // Two agents that write to each other share a line.
              .filter(({ from, to }) => from < to || !messages.some((other) => other.from === to && other.to === from))
              .map(({ from, to }, i) => (
                <line
                  key={`${mode}-${count}-${from}-${to}`}
                  x1={at(from).x}
                  y1={at(from).y}
                  x2={at(to).x}
                  y2={at(to).y}
                  strokeWidth={isBroadcast ? 0.35 : 0.8}
                  opacity={isBroadcast ? 0.75 : 0.9}
                  style={{ animationDelay: `${round(i * 0.012)}s` }}
                />
              ))}
          </svg>
          {messages
            // In a broadcast, enough of them to show what it's like.
            .filter(({ from, to }) => !isBroadcast || (to - from + count) % count < 4)
            .map(({ from, to }, i) => (
              <span
                key={`${mode}-${count}-${from}-${to}`}
                className={styles.message}
                style={vars({
                  "--x": `${at(from).x}%`,
                  "--y": `${at(from).y}%`,
                  "--far": `${round(at(to).x - at(from).x)}cqw`,
                  "--down": `${round(at(to).y - at(from).y)}cqw`,
                  "--after": `${round((i * 0.37) % 2.4)}s`,
                })}
              />
            ))}
          {agents.map((agent, i) => (
            <div key={agent.on} className={styles.agent} style={vars({ "--x": `${at(i).x}%`, "--y": `${at(i).y}%`, "--dx": round(cos(i, count)), "--dy": round(sin(i, count)) })}>
              <span>{agent.on}</span>
            </div>
          ))}
        </div>
        <div style={vars({ "--c": MODES[mode].rgb })}>
          <dl className={styles.counts}>
            <div>
              <dt>messages to read in all</dt>
              <dd>{messages.length}</dd>
            </div>
            <div>
              <dt>{isBroadcast ? "for each agent" : "for each agent, on average"}</dt>
              <dd>{messages.length / count}</dd>
            </div>
          </dl>
          <Stack shown={mode} className={styles.words}>
            <p>
              Broadcast sends every message to every agent, so traffic grows as O(N²) and most of what lands in each
              context window is irrelevant.
            </p>
            <p>
              Agent Mail sends each message only to the agents it concerns and uses advisory locks, so the noise each
              agent sees stays constant as the swarm grows.
            </p>
          </Stack>
          <div className={styles.size}>
            <p>{count} agents</p>
            <Scrubber label="Agents in the swarm" max={AGENTS.length - FEWEST} value={count - FEWEST} onChange={(value) => setCount(value + FEWEST)} says={`${count} agents`} />
          </div>
        </div>
      </div>
    </Exhibit>
  );
}
