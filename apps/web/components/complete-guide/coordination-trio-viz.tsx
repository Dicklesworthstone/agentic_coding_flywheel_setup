"use client";

import { RotateCcw } from "lucide-react";
import { useState } from "react";
import { spectrumRgb } from "@/lib/utils";
import styles from "./coordination-trio.module.css";
import { Action, Exhibit, lit, round, Stack, vars } from "./exhibit";

const TOOLS = [
  {
    name: "Beads",
    colour: 0.98,
    x: 260,
    y: 88,
    desc: "The task graph records what work exists and what depends on what. br keeps it in the repo.",
    without: "Agents have no shared list of the work, so they duplicate each other's tasks and miss prerequisites.",
  },
  {
    name: "Agent Mail",
    colour: 0.02,
    x: 82,
    y: 360,
    desc: "Mail threads and file reservations let many agents work in one repo without editing the same files at once.",
    without:
      "Agents cannot agree on who owns which files or pass details along at a handoff, so merge conflicts and stale assumptions pile up.",
  },
  {
    name: "bv",
    colour: 0.55,
    x: 438,
    y: 360,
    desc: "bv runs graph analysis on the bead graph to rank the work, so agents take the bottlenecks first.",
    without:
      "Agents pick from a flat list, so bottleneck beads stay blocked while agents work on lower-value tasks.",
  },
] as const;

/** What two of them do for each other, and where it's written: beside their beam, outside the triangle. */
const LINKS = [
  { between: [0, 1], says: "Bead IDs thread communication", side: "left", x: 158, y: 196 },
  { between: [0, 2], says: "Dependency graph drives triage", side: "right", x: 362, y: 196 },
  { between: [1, 2], says: "Reservations inform availability", side: "below", x: 260, y: 378 },
] as const;

const at = (x: number, y: number) => vars({ "--x": `${round((x / 520) * 100)}%`, "--y": `${round((y / 450) * 100)}%` });

export function CoordinationTrioViz() {
  const [removed, setRemoved] = useState<number | null>(null);
  const isOut = (between: readonly number[]) => (removed !== null && between.includes(removed) ? "" : undefined);
  return (
    <Exhibit
      title="Each does a job the other two can’t"
      intro="Click a tool to take it away and see what the swarm loses without it."
      controls={
        <Action icon={RotateCcw} onClick={() => setRemoved(null)} disabled={removed === null}>
          Put it back
        </Action>
      }
    >
      <div className="grid items-center gap-x-16 gap-y-10 lg:grid-cols-2">
        <div className={styles.trio}>
          <svg viewBox="0 0 520 450" aria-hidden="true">
            <defs>
              {LINKS.map(({ between: [a, b] }) => (
                <linearGradient key={`${a}${b}`} id={`trio-${a}${b}`} gradientUnits="userSpaceOnUse" x1={TOOLS[a].x} y1={TOOLS[a].y} x2={TOOLS[b].x} y2={TOOLS[b].y}>
                  <stop offset="0.15" stopColor={`rgb(${spectrumRgb(TOOLS[a].colour)})`} />
                  <stop offset="0.85" stopColor={`rgb(${spectrumRgb(TOOLS[b].colour)})`} />
                </linearGradient>
              ))}
              <filter id="trio-soft" filterUnits="userSpaceOnUse" x="-60" y="-60" width="640" height="570">
                <feGaussianBlur stdDeviation="13" />
              </filter>
            </defs>
            {LINKS.map(({ between: [a, b] }) => {
              const line = `M${TOOLS[a].x} ${TOOLS[a].y} L${TOOLS[b].x} ${TOOLS[b].y}`;
              const stroke = `url(#trio-${a}${b})`;
              return (
                <g key={`${a}${b}`}>
                  <path className={styles.broken} d={line} />
                  <path className={styles.beam} data-soft="" data-out={isOut([a, b])} d={line} stroke={stroke} filter="url(#trio-soft)" />
                  <path className={styles.beam} data-out={isOut([a, b])} d={line} stroke={stroke} />
                </g>
              );
            })}
          </svg>
          {LINKS.map(({ between, says, side, x, y }) => (
            <p key={says} data-side={side} data-out={isOut(between)} className={styles.link} style={at(x, y)}>
              {says}
            </p>
          ))}
          {TOOLS.map((tool, i) => (
            <button
              key={tool.name}
              type="button"
              aria-label={`Remove ${tool.name}`}
              aria-pressed={i === removed}
              onClick={() => setRemoved(i === removed ? null : i)}
              style={{ ...lit(tool.colour), ...at(tool.x, tool.y) }}
            >
              {tool.name}
            </button>
          ))}
        </div>

        <Stack shown={removed === null ? 0 : removed + 1} live className={styles.words}>
          {[
            <div key="all">
              <h4>All three together</h4>
              <dl>
                {TOOLS.map((tool) => (
                  <div key={tool.name} style={lit(tool.colour)}>
                    <dt>{tool.name}</dt>
                    <dd>{tool.desc}</dd>
                  </div>
                ))}
              </dl>
            </div>,
            ...TOOLS.map((tool) => (
              <div key={tool.name}>
                <h4>Without {tool.name}</h4>
                <p>{tool.without}</p>
              </div>
            )),
          ]}
        </Stack>
      </div>
    </Exhibit>
  );
}
