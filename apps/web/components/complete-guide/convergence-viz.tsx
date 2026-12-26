"use client";

import { useState } from "react";
import styles from "./convergence.module.css";
import { Choices, Exhibit, lit, round, Scrubber, vars } from "./exhibit";

// Thresholds and signals follow the guide: finalize at 0.75+, diminishing
// returns above 0.90, keep iterating below 0.50.
const READY = 0.75;

function phaseOf(score: number) {
  if (score < 0.2) return "Major fixes";
  if (score < 0.5) return "Architecture";
  if (score < READY) return "Refinement";
  if (score < 0.95) return "Polishing";
  return "Steady state";
}

function verdictOn(score: number) {
  if (score < 0.5) return "Keep polishing. The structure still changes a lot between rounds.";
  if (score < READY) return "Good progress. Run one or two more rounds.";
  if (score < 0.9) return "Ready to move on to implementation.";
  return "Diminishing returns. Stop polishing and start implementing.";
}

const SIGNALS = [
  { name: "Output size shrinking", weight: 0.35, colour: 0 },
  { name: "Change velocity slowing", weight: 0.35, colour: 0.75 },
  { name: "Content similarity rising", weight: 0.3, colour: 1 },
] as const;

const PRESETS = [
  { name: "Draft", values: [0.1, 0.12, 0.1] },
  { name: "Mid", values: [0.55, 0.6, 0.5] },
  { name: "Ready", values: [0.8, 0.78, 0.8] },
  { name: "Ship", values: [0.95, 0.96, 0.95] },
];

/** Spread evenly over a disc, each signal's specks all over it. */
const SPECKS = Array.from({ length: 96 }, (_, i) => {
  const angle = i * 2.39996;
  const reach = Math.sqrt((i + 0.5) / 96);
  return { signal: (i * 7) % 3, x: round(Math.cos(angle) * reach, 3), y: round(Math.sin(angle) * reach, 3), size: 5 + ((i * 11 + 7) % 30) / 6 };
});

/** How far a signal's specks reach. At 75% they're just inside the ring. */
const reachAt = (value: number) => `${round(48 - value * 37)}cqw`;

export function ConvergenceViz() {
  const [values, setValues] = useState([0.3, 0.2, 0.4]);
  // What's judged is the number on the page, not what's left of it behind the point.
  const score = round(SIGNALS.reduce((total, signal, i) => total + values[i] * signal.weight, 0) + 1e-9);
  return (
    <Exhibit
      title="Watch the beads settle"
      intro="Drag the three signals, or pick how far along the beads are. The weighted score tells you when they’re ready for implementation."
      controls={
        <Choices
          label="How far along the beads are"
          options={PRESETS}
          chosen={PRESETS.findIndex((preset) => preset.values.every((value, i) => value === values[i]))}
          onChoose={(i) => setValues(PRESETS[i].values)}
        />
      }
    >
      <div className="grid items-center gap-x-16 gap-y-8 lg:grid-cols-2">
        <div aria-hidden="true" className={styles.cloud} style={vars({ "--score": score })}>
          <div className={styles.specks}>
            {SPECKS.map(({ signal, x, y, size }, i) => (
              <i key={i} style={{ ...lit(SIGNALS[signal].colour), ...vars({ "--x": x, "--y": y, "--size": `${round(size)}px`, "--reach": reachAt(values[signal]) }) }} />
            ))}
          </div>
          <div className={styles.ring} data-on={score >= READY ? "" : undefined}>
            <span>Ready</span>
          </div>
        </div>
        <div>
          <p className={styles.score}>
            {Math.round(score * 100)}
            <span>%</span>
          </p>
          <p className={styles.phase}>{phaseOf(score)}</p>
          <p className={styles.verdict}>{verdictOn(score)}</p>
          <div className={styles.signals}>
            {SIGNALS.map((signal, i) => (
              <div key={signal.name} style={lit(signal.colour)}>
                <p>
                  {signal.name} <span>{round(signal.weight * 100)}% of the score</span>
                </p>
                <Scrubber
                  label={signal.name}
                  max={1}
                  step={0.01}
                  value={values[i]}
                  onChange={(value) => setValues(values.map((old, j) => (i === j ? value : old)))}
                  says={`${Math.round(values[i] * 100)} percent`}
                />
              </div>
            ))}
          </div>
        </div>
      </div>
    </Exhibit>
  );
}
