"use client";

import { RotateCcw } from "lucide-react";
import { useState } from "react";
import { spectrumRgb } from "@/lib/utils";
import { Action, Exhibit, round, Stack, vars, WRONG } from "./exhibit";
import styles from "./representation-ladder.module.css";

const LAYERS = [
  {
    name: "Plan",
    price: 1,
    colour: 0,
    title: "Caught in the plan",
    now: "No beads or code have been built on the mistake yet, so the fix is an edit to the prose.",
    fix: "Fix the prose, rethink the architecture, and keep the blast radius confined to reasoning.",
  },
  {
    name: "Beads",
    price: 5,
    colour: 0.5,
    title: "Caught in the beads",
    now: "The beads now encode the mistake, so task boundaries, dependency edges, and priorities all have to be checked again by hand.",
    fix: "A fix means rewriting beads and their dependencies, which costs coordination time.",
  },
  {
    name: "Code",
    price: 25,
    colour: 1,
    title: "Caught in the code",
    now: "Agents have already implemented the mistake, so the code built on it has to be rewritten and tested again.",
    fix: "A fix costs twice: you write the new code and clean up the old.",
  },
] as const;

/** How wide a disc is, so that its area is its price. */
const across = (price: number) => `${round(Math.sqrt(price) * 11.3)}cqw`;

export function RepresentationLadder() {
  /** The layer the mistake was caught in. */
  const [caught, setCaught] = useState<number | null>(null);
  return (
    <Exhibit
      title="The same mistake, at three prices"
      intro="The later you catch a mistake, the more has been built on it, and the more of it you have to redo. Pick where you catch it."
      controls={
        <Action icon={RotateCcw} onClick={() => setCaught(null)} disabled={caught === null}>
          Start over
        </Action>
      }
    >
      <div className="grid items-center gap-x-16 gap-y-10 lg:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]">
        <div role="group" aria-label="Where the mistake is caught" className={styles.discs}>
          {LAYERS.map((layer, i) => {
            const state = caught === null ? undefined : i <= caught ? "wrong" : "unbuilt";
            return (
              <button
                key={layer.name}
                type="button"
                aria-label={`Catch it in the ${layer.name.toLowerCase()}, at ${layer.price === 1 ? "the lowest price" : `${layer.price} times the price`}`}
                aria-pressed={i === caught}
                data-state={state}
                onClick={() => setCaught(i)}
                style={vars({ "--c": state === "wrong" ? WRONG : spectrumRgb(layer.colour), "--across": across(layer.price) })}
              >
                <span className={styles.disc}>{layer.price}×</span>
                {layer.name}
              </button>
            );
          })}
        </div>
        <Stack shown={caught === null ? 0 : caught + 1} live className={styles.words}>
          {[
            <div key="none">
              <h4>Plan first</h4>
              <p>The plan is the cheapest place to reason about the whole system. A fix is an edit to the plan. No code changes.</p>
            </div>,
            ...LAYERS.map((layer) => (
              <div key={layer.name}>
                <h4>{layer.title}</h4>
                <p>{layer.now}</p>
                <p>{layer.fix}</p>
              </div>
            )),
          ]}
        </Stack>
      </div>
    </Exhibit>
  );
}
