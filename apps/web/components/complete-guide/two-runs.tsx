"use client";

import { Check, Play, RotateCcw } from "lucide-react";
import type { ReactNode } from "react";
import { Action, Exhibit, Scrubber, Stack, useSteps, vars } from "./exhibit";
import styles from "./two-runs.module.css";

export interface Bar {
  /** The task, or what else the agent is doing. */
  what: string;
  from: number;
  /** For how many moments. */
  lasts: number;
  /** Getting ready, or time that's wasted. */
  kind?: "ready" | "lost";
  isDone?: boolean;
}

export interface Run {
  title: string;
  colour: string;
  /** What each agent does. */
  agents: Bar[][];
  /** The three figures at each moment. */
  tally: (readonly [string, string, string])[];
  /** What's going on at each moment. */
  says?: string[];
}

interface TwoRunsProps {
  title: string;
  intro: ReactNode;
  /** The one that goes wrong comes first. */
  runs: [Run, Run];
  /** What the three figures count. The last two are better at zero. */
  counts: readonly [string, string, string];
  /** What's going on in both of them at each moment. */
  says?: string[];
}

/** The same agents with the same work on the same clock, twice. */
export function TwoRuns({ title, intro, runs, counts, says }: TwoRunsProps) {
  const count = runs[0].tally.length;
  const { ref, step, pick, start, isPlaying, isStill } = useSteps({ count, every: 2500, after: null });
  const isOver = step === count - 1;
  // With reduced motion nothing plays: there's the start, and there's the outcome.
  const names = isStill ? ["Show the outcome", "Back to the start"] : ["Start simulation", "Replay simulation"];
  return (
    <Exhibit
      ref={ref}
      title={title}
      intro={intro}
      controls={
        <Action icon={isOver ? RotateCcw : Play} onClick={isStill && isOver ? () => pick(0) : start} disabled={isPlaying && !isStill}>
          {names[isOver ? 1 : 0]}
        </Action>
      }
    >
      <div className={styles.runs}>
        {runs.map((run) => (
          <section key={run.title} aria-label={run.title} className={styles.run} style={vars({ "--c": run.colour, "--moments": count, "--now": `${((step + 1) / count) * 100}%` })}>
            <h4>{run.title}</h4>
            <div className={styles.lanes}>
              {run.agents.map((bars, agent) => (
                <div key={agent} className={styles.lane}>
                  <b>A{agent + 1}</b>
                  <div>
                    <div className={styles.past}>
                      {bars.map((bar) => (
                        <span key={bar.from} data-kind={bar.kind} className={styles.bar} style={vars({ "--from": bar.from, "--for": bar.lasts })}>
                          {bar.what}
                          {/* It counts, here and below, once the clock has moved past it. */}
                          {bar.isDone && <Check data-on={bar.from + bar.lasts <= step ? "" : undefined} aria-hidden="true" />}
                        </span>
                      ))}
                    </div>
                  </div>
                </div>
              ))}
              <div aria-hidden="true" className={styles.now} />
            </div>
            <dl>
              {counts.map((name, i) => (
                <div key={name}>
                  <dt>{name}</dt>
                  <dd data-bad={i && run === runs[0] && run.tally[step][i] !== "0" ? "" : undefined}>{run.tally[step][i]}</dd>
                </div>
              ))}
            </dl>
            {run.says && (
              <Stack shown={step} className={styles.says}>
                {run.says.map((words) => (
                  <p key={words}>{words}</p>
                ))}
              </Stack>
            )}
          </section>
        ))}
      </div>
      <div className={styles.clock}>
        <Scrubber label="Moment in both runs" max={count - 1} value={step} onChange={pick} says={`${step + 1} of ${count}`} />
      </div>
      {says && (
        <Stack shown={step} className={styles.story}>
          {says.map((words) => (
            <p key={words}>{words}</p>
          ))}
        </Stack>
      )}
    </Exhibit>
  );
}
