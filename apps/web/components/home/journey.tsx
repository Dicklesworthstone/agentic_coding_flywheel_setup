import type { CSSProperties } from "react";
import { WIZARD_STEP_LIST } from "@/lib/wizardStepList";
import styles from "./story.module.css";

const STOPS = [
  [25, 223, 232],
  [92, 136, 255],
  [170, 112, 255],
  [255, 87, 189],
  [255, 176, 74],
] as const;

/** A point on the page's spectrum, from 0 (cyan) to 1 (amber). */
function spectrumAt(t: number): string {
  const at = Math.min(Math.max(t, 0), 1) * (STOPS.length - 1);
  const i = Math.min(Math.floor(at), STOPS.length - 2);
  const mix = STOPS[i].map((from, c) => Math.round(from + (STOPS[i + 1][c] - from) * (at - i)));
  return `rgb(${mix.join(" ")})`;
}

export function Journey() {
  return (
    <ol className={styles.steps}>
      {WIZARD_STEP_LIST.map((step, i) => (
        <li key={step.id} style={{ "--c": spectrumAt(i / (WIZARD_STEP_LIST.length - 1)) } as CSSProperties}>
          <span aria-hidden="true">{step.id}</span>
          <div>
            <h3>{step.title}</h3>
            <p>{step.description}</p>
          </div>
        </li>
      ))}
    </ol>
  );
}
