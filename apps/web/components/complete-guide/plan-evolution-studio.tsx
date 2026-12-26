"use client";

import { type CSSProperties, useState } from "react";
import { COMPLETE_GUIDE_MODELS } from "@/lib/complete-guide";
import { Exhibit, lit, round, Scrubber, Stack, vars } from "./exhibit";
import styles from "./plan-evolution.module.css";

const DIMENSIONS = ["Architecture", "Workflow coverage", "Failure modes", "Novel ideas", "Execution readiness"] as const;

/** How well each model's own plan covers the five dimensions, in that order. */
const MODELS = [
  {
    name: COMPLETE_GUIDE_MODELS.leadPlanner,
    role: "Lead planner and arbiter",
    brings: "Whole-system design. Blends every edition into one plan.",
    without: "Without the lead’s edition, the blend has no backbone and no one checks the facts it borrows.",
    covers: [90, 75, 70, 70, 85],
  },
  {
    name: COMPLETE_GUIDE_MODELS.gptPro,
    role: "Competing first draft, review rounds",
    brings: "Ideas the lead’s draft lacked. Round after round of revisions.",
    without: "Without it, the plan gets fewer deep review rounds and none of the ideas only its draft had.",
    covers: [90, 80, 85, 85, 70],
  },
  {
    name: COMPLETE_GUIDE_MODELS.openaiPlanner,
    role: "Competing plan, adversarial review",
    brings: "Correctness contracts. Long adversarial audits.",
    without: "Without it, contradictions between subsystems survive into the beads.",
    covers: [85, 70, 90, 65, 75],
  },
  {
    name: COMPLETE_GUIDE_MODELS.antigravity,
    role: "Competing plan, coverage expander",
    brings: "Alternative framings. Missed edge cases.",
    without: "Without it, the plan has fewer alternative framings to choose from.",
    covers: [65, 95, 80, 80, 65],
  },
] as const;

/** Five stages of refinement, not five rounds: a real plan gets at least 8-10 review rounds, several per stage. */
const STAGES = ["Raw merge", "First integration", "Revision pressure", "Fresh-eyes polish", "Converged draft"] as const;
const MEANWHILE = [
  "The plan is still taking in the best ideas from each proposal and closing obvious gaps.",
  "Each fresh round resolves contradictions and finds new edge cases.",
  "Further rounds now make only small improvements.",
];

const CENTRE = { x: 50, y: 52 };
/** How far from the middle a score is. Nothing here is below 48, so that's about where the web begins. */
const reach = (score: number) => 3 + ((score - 45) / 55) * 32;
const point = (i: number, distance: number) => {
  const angle = (i / DIMENSIONS.length) * 2 * Math.PI - Math.PI / 2;
  return { x: round(CENTRE.x + Math.cos(angle) * distance), y: round(CENTRE.y + Math.sin(angle) * distance) };
};
const outline = (scores: readonly number[]) =>
  `${scores.map((score, i) => `${i ? "L" : "M"}${point(i, reach(score)).x} ${point(i, reach(score)).y}`).join(" ")} Z`;

export function PlanEvolutionStudio() {
  const [isIn, setIsIn] = useState(MODELS.map(() => true));
  const [stage, setStage] = useState(2);
  const count = isIn.filter(Boolean).length;

  // At best the merge has the best of every plan in it, and what they spark off
  // in each other. It gets there as it's worked through.
  const scores = DIMENSIONS.map((_, d) => {
    const best = Math.max(...MODELS.map((model, m) => (isIn[m] ? model.covers[d] : 0)));
    return Math.min(99, Math.round(best * (0.8 + stage * 0.05) + (count - 1) * 2));
  });
  const total = Math.round(scores.reduce((sum, score) => sum + score, 0) / scores.length);
  const merged = outline(scores);

  return (
    <Exhibit
      title="Four plans, merged into one"
      intro="Switch a model’s plan off and see what the merged plan loses. Plans from models with different strengths, revised over many fresh review rounds, leave fewer surprises for implementation."
    >
      <div className="grid items-center gap-x-14 gap-y-10 lg:grid-cols-[minmax(0,1.1fr)_minmax(0,1fr)]">
        <div>
          <div className={styles.web}>
            <svg viewBox="0 2 100 96" aria-hidden="true">
              {[58, 72, 86, 100].map((ring) => (
                <path key={ring} className={styles.grid} d={outline(DIMENSIONS.map(() => ring))} />
              ))}
              {DIMENSIONS.map((name, i) => (
                <line key={name} className={styles.grid} x1={CENTRE.x} y1={CENTRE.y} x2={point(i, reach(100)).x} y2={point(i, reach(100)).y} />
              ))}
              {MODELS.map((model, m) => (
                <path key={model.name} data-out={isIn[m] ? undefined : ""} className={styles.shape} style={lit(m / 3)} d={outline(model.covers)} />
              ))}
              {/* The style is what a browser can move from one shape to the next. */}
              <path className={styles.merged} d={merged} style={{ d: `path("${merged}")` } as CSSProperties} />
            </svg>
            {DIMENSIONS.map((name, i) => {
              // The two at the sides stand above their corners, against the edge.
              const side = i === 1 ? "right" : i === 4 ? "left" : undefined;
              const { x, y } = point(i, side ? 33 : 42);
              return (
                <p
                  key={name}
                  data-side={side}
                  className={styles.axis}
                  style={vars({ "--x": `${x}%`, "--y": `${round(((y - 2) / 96) * 100)}%` })}
                >
                  {name} <b>{scores[i]}%</b>
                </p>
              );
            })}
          </div>
          <div className={styles.refine}>
            <p>
              <b>{STAGES[stage]}</b>
              <span>
                Refinement stage {stage + 1} of {STAGES.length}
              </span>
            </p>
            <Scrubber
              label="Refinement stage"
              max={STAGES.length - 1}
              value={stage}
              onChange={setStage}
              says={`Stage ${stage + 1} of ${STAGES.length}: ${STAGES[stage]}`}
            />
            <Stack shown={stage < 2 ? 0 : stage < 4 ? 1 : 2} className={styles.says}>
              {MEANWHILE.map((words) => (
                <p key={words}>{words}</p>
              ))}
            </Stack>
          </div>
        </div>
        <div>
          <p className={styles.score}>
            <b>{total}%</b>
            <span>Hybrid plan quality</span>
          </p>
          <div role="group" aria-label="Plans in the merge" className={styles.models}>
            {MODELS.map((model, m) => (
              <button
                key={model.name}
                type="button"
                aria-pressed={isIn[m]}
                // One plan always stays: there's nothing to merge without any.
                onClick={() => (isIn[m] && count === 1 ? undefined : setIsIn(isIn.map((is, i) => (i === m ? !is : is))))}
                style={lit(m / 3)}
              >
                <b>{model.name}</b>
                <span>{model.role}</span>
                <span className={styles.what}>
                  <span aria-hidden={!isIn[m]} data-out={isIn[m] ? undefined : ""}>
                    {model.brings}
                  </span>
                  <span aria-hidden={isIn[m]} data-loss="" data-out={isIn[m] ? "" : undefined}>
                    {model.without}
                  </span>
                </span>
              </button>
            ))}
          </div>
        </div>
      </div>
    </Exhibit>
  );
}
