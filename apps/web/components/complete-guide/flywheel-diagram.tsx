"use client";

import { Bot, FileText, Lightbulb, Shapes, ShieldCheck } from "lucide-react";
import { Fragment, useState } from "react";
import { Slab } from "@/components/ui/slab";
import { spectrumRgb } from "@/lib/utils";
import { AutoToggle, Choices, Exhibit, lit, round, Stack, useSteps, vars } from "./exhibit";
import styles from "./flywheel-diagram.module.css";

const STAGES = [
  {
    label: "Intent",
    icon: Lightbulb,
    input: "Fuzzy goals",
    output: "Mental model",
    effect: "Turns fuzzy goals into a clear idea of what to build and why.",
  },
  {
    label: "Plan",
    icon: FileText,
    input: "Mental model",
    output: "Markdown plan",
    effect: "Settles the architecture of the whole system in the plan.",
  },
  {
    label: "Translation",
    icon: Shapes,
    input: "Markdown plan",
    output: "Bead graph",
    effect: "Turns the plan into beads that agents can claim and implement.",
  },
  {
    label: "Execution",
    icon: Bot,
    input: "Beads and AGENTS.md",
    output: "Code changes",
    effect: "Agents implement the beads, following AGENTS.md.",
  },
  {
    label: "Harden",
    icon: ShieldCheck,
    input: "Code changes",
    output: "Verified system",
    effect: "Review and testing verify the code and record what was learned for the next cycle.",
  },
] as const;

const COUNT = STAGES.length;
const place = (i: number) => i / (COUNT - 1);

/** After how many turns, how much more comes out, and how fast it goes round by then. */
const DEPTHS = [
  { name: "1 turn", turns: 1, output: "1×", lap: 11 },
  { name: "3 turns", turns: 3, output: "1.8×", lap: 6 },
  { name: "6 turns", turns: 6, output: "3.2×", lap: 3.2 },
];

const GAINS = [
  { name: "Return on planning", from: 58, by: 12 },
  { name: "Swarm determinism", from: 42, by: 18 },
  { name: "Reusable memory", from: 28, by: 24 },
] as const;

const CENTRE = { x: 280, y: 278 };
const RADIUS = 206;
/** From one turn of the spiral to the next. */
const APART = 21;
const TURNS = 6;
/** Straight pieces to a turn: enough that it looks round. */
const PARTS = 64;

/** A point on the spiral, by how many turns it is from its end. The end is at the top. */
const spiral = (back: number) => {
  const angle = -Math.PI / 2 - back * 2 * Math.PI;
  const radius = RADIUS - back * APART;
  return `${round(CENTRE.x + Math.cos(angle) * radius, 1)} ${round(CENTRE.y + Math.sin(angle) * radius, 1)}`;
};

const SPIRAL = Array.from({ length: TURNS }, (_, back) =>
  Array.from({ length: PARTS }, (_, i) => {
    // One turn starts in the first stage's colour and ends in the last one's.
    const share = 1 - i / PARTS;
    return { d: `M${spiral(back + i / PARTS)} L${spiral(back + (i + 1.3) / PARTS)}`, stroke: `rgb(${spectrumRgb(round(Math.min(1, share * 1.2)))})` };
  }),
);

const where = (i: number) => {
  const angle = -Math.PI / 2 + (i / COUNT) * 2 * Math.PI;
  // The spiral draws in a little on the way back from its end.
  const radius = RADIUS - (1 - i / COUNT) * APART * (i ? 1 : 0);
  return vars({
    "--x": `${round(((CENTRE.x + Math.cos(angle) * radius) / 560) * 100)}%`,
    "--y": `${round(((CENTRE.y + Math.sin(angle) * radius) / 540) * 100)}%`,
    "--side": Math.sin(angle) > 0 ? 1 : -1,
    "--out": round(Math.cos(angle)),
  });
};

export function FlywheelDiagram() {
  const { ref, ...steps } = useSteps({ count: COUNT, every: 2600, autoPlay: true });
  const { step } = steps;
  const [depth, setDepth] = useState(1);
  const { turns, lap } = DEPTHS[depth];
  return (
    <Exhibit
      ref={ref}
      title="Each turn speeds up the next"
      intro="Every completed cycle leaves a better plan, better beads, and a better AGENTS.md for the next one, so the same project gets faster and safer. This is the compounding return on planning."
      controls={<AutoToggle name="Auto-Tour" steps={steps} />}
    >
      <div className="grid items-center gap-x-16 gap-y-10 lg:grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)]">
        <div className={styles.wheel}>
          <svg viewBox="0 0 560 540" aria-hidden="true">
            <defs>
              <filter id="spiral-glow" filterUnits="userSpaceOnUse" x="-40" y="-40" width="640" height="620">
                <feGaussianBlur stdDeviation="13" />
              </filter>
            </defs>
            {SPIRAL.map((parts, back) => (
              <g key={back} data-on={back < turns ? "" : undefined} className={styles.turn} style={vars({ "--from-last": back })}>
                {back === 0 && (
                  <g filter="url(#spiral-glow)" opacity="0.75">
                    {parts.map((part) => (
                      <path key={part.d} {...part} strokeWidth="13" />
                    ))}
                  </g>
                )}
                <g opacity={round(1 - back * 0.13)}>
                  {parts.map((part) => (
                    <path key={part.d} {...part} strokeWidth={round(7 - back * 0.85)} />
                  ))}
                </g>
              </g>
            ))}
            {!steps.isStill && (
              <g className={styles.light} style={vars({ "--lap": `${lap}s` })}>
                {[0, 1, 2, 3, 4, 5, 6, 7].map((i) => (
                  <circle
                    key={i}
                    cx={round(CENTRE.x + Math.cos(-i * 0.04) * (RADIUS - 8))}
                    cy={round(CENTRE.y + Math.sin(-i * 0.04) * (RADIUS - 8))}
                    r={round(6 - i * 0.6)}
                    fill="#fff"
                    opacity={round(1 - i * 0.12)}
                  />
                ))}
              </g>
            )}
          </svg>
          <p className="sr-only">Output after {DEPTHS[depth].name}: {DEPTHS[depth].output}</p>
          <div aria-hidden="true" className={styles.output}>
            {DEPTHS.map((option, i) => (
              <div key={option.name} data-shown={i === depth ? "" : undefined}>
                <Slab rgb={spectrumRgb(0.62)}>{option.output}</Slab>
              </div>
            ))}
            <span>output</span>
          </div>
          {STAGES.map((stage, i) => {
            const Icon = stage.icon;
            return (
              <Fragment key={stage.label}>
                <button type="button" aria-label={`Stage: ${stage.label}`} aria-pressed={i === step} onClick={() => steps.pick(i)} className={styles.stage} style={{ ...lit(place(i)), ...where(i) }}>
                  <Icon aria-hidden="true" />
                </button>
                <span aria-hidden="true" data-on={i === step ? "" : undefined} className={styles.name} style={where(i)}>
                  {stage.label}
                </span>
              </Fragment>
            );
          })}
        </div>

        <div>
          <Stack shown={step}>
            {STAGES.map((stage, i) => (
              <div key={stage.label} className={styles.words} style={lit(place(i))}>
                <h4>{stage.label}</h4>
                <p>{stage.effect}</p>
                <dl>
                  <div>
                    <dt>What goes in</dt>
                    <dd>{stage.input}</dd>
                  </div>
                  <div>
                    <dt>What comes out</dt>
                    <dd>{stage.output}</dd>
                  </div>
                </dl>
              </div>
            ))}
          </Stack>
          <div className="mt-8">
            <Choices label="How many times it has gone around" options={DEPTHS} chosen={depth} onChoose={setDepth} />
            <div className={styles.gains}>
              {GAINS.map((gain, i) => (
                <div key={gain.name} style={{ ...lit(i / 2), ...vars({ "--full": `${gain.from + gain.by * depth}%` }) }}>
                  <p>{gain.name}</p>
                  <div aria-hidden="true" className={styles.bar} />
                </div>
              ))}
            </div>
          </div>
        </div>
      </div>
    </Exhibit>
  );
}
