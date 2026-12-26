"use client";

import { useState } from "react";
import { spectrumRgb } from "@/lib/utils";
import styles from "./context-horizon.module.css";
import { Exhibit, round, Scrubber, vars, WRONG } from "./exhibit";

/** The heights are a part of the picture's. The limit is at 66% of it. */
const LIMIT = 66;
/** Abstractions scale well: the plan grows with the logarithm of the project. */
const planAt = (scale: number) => 9 + Math.log10(scale + 1) * 11;
/** Details don't: the code grows with its square. */
const codeAt = (scale: number) => 9 + (scale * scale) / 55;

export function ContextHorizonViz() {
  const [scale, setScale] = useState(20);
  const plan = planAt(scale);
  const code = codeAt(scale);
  const isOver = code > LIMIT;
  return (
    <Exhibit
      title="The plan still fits. The code doesn’t"
      intro="Drag the project from prototype to production. Its plan stays small enough for a model to hold all at once. Its code soon isn’t."
    >
      <div aria-hidden="true" className={styles.sky}>
        <p className={styles.limitName}>All a model can hold at once</p>
        <div className={styles.limit} />
        <div className={styles.column} style={vars({ "--left": "10%", "--c": spectrumRgb(0) })}>
          <div className={styles.pages} style={vars({ "--tall": `calc(${round(plan)} * clamp(20rem, 60vw, 27rem) / 100)` })} />
        </div>
        <div className={styles.column} style={vars({ "--left": "56%", "--c": spectrumRgb(1), "--tall": `calc(${round(code)} * clamp(20rem, 60vw, 27rem) / 100)` })}>
          <div className={styles.over} style={vars({ "--c": WRONG })}>
            <div className={styles.pages} />
          </div>
          <div className={styles.under}>
            <div className={styles.pages} />
          </div>
        </div>
      </div>
      <div className={styles.names}>
        <p style={vars({ "--left": "10%" })}>
          <b>The plan</b> fits
        </p>
        <p data-over={isOver ? "" : undefined} style={vars({ "--left": "56%" })}>
          <b>The code</b> {isOver ? "gets cut off" : "fits, for now"}
        </p>
      </div>
      <div className={styles.slide}>
        <Scrubber
          label="Scale from prototype to production"
          max={100}
          value={scale}
          onChange={setScale}
          says={`${scale} percent of the way from prototype to production`}
        />
        <span aria-hidden="true">Prototype</span>
        <span aria-hidden="true">Production</span>
      </div>
    </Exhibit>
  );
}
