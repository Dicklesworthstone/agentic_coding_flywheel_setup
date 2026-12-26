"use client";

import { Code, Compass, FileText, GitBranch, Mail } from "lucide-react";
import { Fragment, useState } from "react";
import { AutoToggle, Exhibit, lit, round, Stack, useSteps, vars } from "@/components/complete-guide/exhibit";
import { spectrumRgb } from "@/lib/utils";
import styles from "./operating-rhythm.module.css";

const STEPS = [
  {
    label: "Plan",
    icon: FileText,
    action: "A lead planner writes the plan, other model families write competing ones, and the lead merges them.",
    output: "A markdown plan covering workflows, constraints, architecture, and tests.",
    timing: "Hours, not minutes",
  },
  {
    label: "Encode",
    icon: GitBranch,
    action: "Have an agent convert the plan into beads with br, then polish them 8-10 times.",
    output: "A dependency graph of self-contained beads (dozens to hundreds).",
    timing: "Hours, including polish",
  },
  {
    label: "Route",
    icon: Compass,
    action: "Run bv --robot-triage to find the most useful ready bead.",
    output: "Ranked recommendations with scores and unblock counts.",
    timing: "Seconds",
  },
  {
    label: "Coordinate",
    icon: Mail,
    action: "Claim the bead in br, reserve files and announce it in Agent Mail.",
    output: "Claim, thread, and file reservations visible to all agents.",
    timing: "A few tool calls",
  },
  {
    label: "Execute & close",
    icon: Code,
    action: "Implement, test, fresh-eyes review, close the bead, and go back to Route.",
    output: "Working code and tests, an updated graph, the next bead ready.",
    timing: "Minutes to hours per bead",
  },
] as const;

const COUNT = STEPS.length;
/** Where the loop begins. The last step leads back here. */
const LOOP = 2;
const place = (i: number) => i / (COUNT - 1);

/* The track is drawn twice: across the page, and down it on a phone, which is
   the same thing turned by a right angle. */
const WIDE = { width: 1000, height: 372, start: 62, middle: 372, x: 730, y: 160, r: 132 };
const TALL = { width: 350, height: 470, start: 36, middle: 122, x: 165, y: 326, r: 102 };

const percent = (value: number, of: number) => `${round((value / of) * 100)}%`;

/** Where each step is on both, and where its name goes from there. */
const SPOTS = [
  { wide: [WIDE.start, WIDE.y + WIDE.r], tall: [TALL.x - TALL.r, TALL.start] },
  { wide: [WIDE.middle, WIDE.y + WIDE.r], tall: [TALL.x - TALL.r, TALL.middle] },
  { wide: [WIDE.x, WIDE.y + WIDE.r], tall: [TALL.x - TALL.r, TALL.y] },
  { wide: [WIDE.x + WIDE.r * 0.866, WIDE.y - WIDE.r / 2], tall: [TALL.x + TALL.r / 2, TALL.y + TALL.r * 0.866] },
  { wide: [WIDE.x - WIDE.r * 0.866, WIDE.y - WIDE.r / 2], tall: [TALL.x + TALL.r / 2, TALL.y - TALL.r * 0.866] },
].map(({ wide, tall }, i) =>
  vars({
    "--x": percent(wide[0], WIDE.width),
    "--y": percent(wide[1], WIDE.height),
    "--px": percent(tall[0], TALL.width),
    "--py": percent(tall[1], TALL.height),
    "--dx": ["0px", "0px", "0px", "3.4rem", "-3.4rem"][i],
    "--dy": i < 3 ? "3.7rem" : "0px",
    "--anchor": ["-50%", "-50%", "-50%", "0%", "-100%"][i],
    "--pdx": ["2.75rem", "2.75rem", "2.6rem", "0px", "0px"][i],
    "--pdy": ["0px", "0px", "-2.4rem", "2.9rem", "-2.9rem"][i],
    "--panchor": i < 3 ? "0%" : "-50%",
  }),
);

function Track({ shape, step, isStill, id }: { shape: typeof WIDE; step: number; isStill: boolean; id: string }) {
  const { width, height, start, middle, x, y, r } = shape;
  const isWide = shape === WIDE;
  const end = isWide ? x : y;
  const line = isWide ? `M${start} ${y + r} H${x}` : `M${x - r} ${start} V${y}`;
  const loopStart = isWide ? 90 : 180;
  const ridden = [0, (middle - start) / (end - start)][step] ?? 1;
  return (
    <svg viewBox={`0 0 ${width} ${height}`} aria-hidden="true" className={isWide ? styles.wide : styles.narrow}>
      <defs>
        <linearGradient id={`${id}-line`} gradientUnits="userSpaceOnUse" x1={isWide ? start : 0} y1={isWide ? 0 : start} x2={isWide ? x : 0} y2={isWide ? 0 : y}>
          <stop stopColor={`rgb(${spectrumRgb(place(0))})`} />
          <stop offset={round((middle - start) / (end - start))} stopColor={`rgb(${spectrumRgb(place(1))})`} />
          <stop offset="1" stopColor={`rgb(${spectrumRgb(place(2))})`} />
        </linearGradient>
        <filter id={`${id}-glow`} x="-40%" y="-40%" width="180%" height="180%">
          <feGaussianBlur stdDeviation="16" />
        </filter>
      </defs>
      <path className={styles.rail} d={line} />
      <circle className={styles.rail} cx={x} cy={y} r={r} />
      <path className={styles.ride} style={vars({ "--ridden": round(ridden) })} d={line} pathLength={1} stroke={`url(#${id}-line)`} />
      <g className={styles.loop} data-on={step >= LOOP ? "" : undefined}>
        {[true, false].map((isGlow) => (
          <g key={String(isGlow)} filter={isGlow ? `url(#${id}-glow)` : undefined} opacity={isGlow ? 0.7 : 1}>
            {/* From one step's colour to the next, in arcs small enough not to show. */}
            {Array.from({ length: 48 }, (_, i) => {
              const from = ((loopStart - (i * 360) / 48) * Math.PI) / 180;
              const to = ((loopStart - ((i + 1.15) * 360) / 48) * Math.PI) / 180;
              const third = (i / 48) * 3;
              const colour = third < 2 ? place(LOOP) + (third / 2) * (1 - place(LOOP)) : 1 - (third - 2) * (1 - place(LOOP));
              return (
                <path
                  key={i}
                  d={`M${round(x + Math.cos(from) * r)} ${round(y + Math.sin(from) * r)} A${r} ${r} 0 0 0 ${round(x + Math.cos(to) * r)} ${round(y + Math.sin(to) * r)}`}
                  fill="none"
                  stroke={`rgb(${spectrumRgb(colour)})`}
                  strokeWidth={isGlow ? 14 : 7}
                />
              );
            })}
          </g>
        ))}
        {!isStill && (
          <g className={styles.train} style={vars({ "--cx": `${x}px`, "--cy": `${y}px` })}>
            {[0, 1, 2, 3, 4, 5, 6, 7].map((i) => (
              <circle key={i} cx={round(x + Math.cos(i * 0.055) * r)} cy={round(y + Math.sin(i * 0.055) * r)} r={round(5.5 - i * 0.55)} fill="#fff" opacity={round(1 - i * 0.12)} />
            ))}
          </g>
        )}
      </g>
    </svg>
  );
}

export function OperatingRhythmViz() {
  const { ref, ...steps } = useSteps({ count: COUNT, every: 3200, after: LOOP });
  const { step } = steps;

  // Going back to the start of the loop is what finishing a bead looks like.
  const [laps, setLaps] = useState({ step: 0, done: 0 });
  if (laps.step !== step) {
    const isBack = laps.step === COUNT - 1 && step === LOOP;
    setLaps({ step, done: step < LOOP ? 0 : laps.done + (isBack ? 1 : 0) });
  }

  return (
    <Exhibit
      ref={ref}
      title="Two steps once, three steps for every bead"
      intro="Planning and encoding are done before any code. Then steps 3 to 5 repeat for every bead, and after a few cycles the loop becomes routine."
      controls={<AutoToggle name="Auto-Play" steps={steps} />}
      className={styles.rhythm}
    >
      <div className={styles.track}>
        <Track id="rhythm-wide" shape={WIDE} step={step} isStill={steps.isStill} />
        <Track id="rhythm-tall" shape={TALL} step={step} isStill={steps.isStill} />
        <p className={styles.laps}>
          <b>{laps.done}</b>
          {laps.done === 1 ? "bead" : "beads"} closed
        </p>
        {STEPS.map((item, i) => {
          const Icon = item.icon;
          return (
            <Fragment key={item.label}>
              <button type="button" aria-label={`Step ${i + 1}: ${item.label}`} aria-pressed={i === step} onClick={() => steps.pick(i)} className={styles.stop} style={{ ...lit(place(i)), ...SPOTS[i] }}>
                <Icon aria-hidden="true" />
              </button>
              <span aria-hidden="true" data-on={i === step ? "" : undefined} className={styles.name} style={SPOTS[i]}>
                {item.label}
              </span>
            </Fragment>
          );
        })}
      </div>
      <Stack shown={step} className={styles.words}>
        {STEPS.map((item, i) => (
          <div key={item.label} className="grid gap-6 lg:gap-14 lg:grid-cols-[minmax(0,15rem)_minmax(0,1fr)]" style={lit(place(i))}>
            <div>
              <h4>{item.label}</h4>
              <p>{item.timing}</p>
            </div>
            <dl>
              <div>
                <dt>What happens</dt>
                <dd>{item.action}</dd>
              </div>
              <div>
                <dt>What comes out</dt>
                <dd>{item.output}</dd>
              </div>
            </dl>
          </div>
        ))}
      </Stack>
    </Exhibit>
  );
}
