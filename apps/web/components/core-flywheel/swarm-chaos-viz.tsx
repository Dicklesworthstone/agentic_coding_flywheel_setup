"use client";

import { WRONG } from "@/components/complete-guide/exhibit";
import { type Bar, TwoRuns } from "@/components/complete-guide/two-runs";
import { spectrumRgb } from "@/lib/utils";

const READING: Bar = { what: "Reading", from: 0, lasts: 1, kind: "ready" };

/* Four agents and six tasks. T2 and T5 wait for T1, and T4 for T2 and T3. */
export function SwarmChaosViz() {
  return (
    <TwoRuns
      title="Why the tools matter"
      intro="A simplified simulation: the same four agents and six tasks, once without the core loop and once with it. T2 and T5 need T1 first, and T4 needs T2 and T3."
      counts={["tasks done", "conflicts", "tokens wasted"]}
      runs={[
        {
          title: "Without the core loop",
          colour: WRONG,
          agents: [
            [READING, { what: "T3 conflict", from: 1, lasts: 2, kind: "lost" }, { what: "T3", from: 3, lasts: 1, isDone: true }],
            [READING, { what: "T5", from: 1, lasts: 1 }, { what: "T5 blocked", from: 2, lasts: 2, kind: "lost" }, { what: "T5", from: 4, lasts: 1 }],
            [READING, { what: "T3 conflict", from: 1, lasts: 2, kind: "lost" }, { what: "T1", from: 3, lasts: 1, isDone: true }],
            [READING, { what: "T6", from: 1, lasts: 2, isDone: true }],
          ],
          tally: [["0/6", "0", "0"], ["0/6", "1", "0"], ["0/6", "1", "4.2k"], ["1/6", "1", "8.4k"], ["3/6", "1", "12.6k"]],
        },
        {
          title: "With the core loop",
          colour: spectrumRgb(0),
          agents: [
            [READING, { what: "T1", from: 1, lasts: 2, isDone: true }, { what: "T2", from: 3, lasts: 1, isDone: true }],
            [READING, { what: "T3", from: 1, lasts: 2, isDone: true }, { what: "T5", from: 3, lasts: 1, isDone: true }],
            [READING, { what: "T6", from: 1, lasts: 2, isDone: true }],
            [READING, { what: "T4", from: 4, lasts: 1 }],
          ],
          tally: [["0/6", "0", "0"], ["0/6", "0", "0"], ["0/6", "0", "0"], ["3/6", "0", "0"], ["5/6", "0", "0"]],
        },
      ]}
      says={[
        "Four agents spin up in parallel and read the same codebase. Without coordination tools, they have no way to know what the others are doing.",
        "Without the core loop, A1 and A3 both grab T3 and collide. With bv routing, each agent picks the most useful unblocked task, claims it in br, and announces it in Agent Mail. T1 comes first, because it unblocks two others.",
        "Without it, A2 burns tokens on T5, which depends on T1, and nobody has started T1. With it, three agents work on T1, T3, and T6, and file reservations keep them out of each other’s files.",
        "Without it, A4 has finished a low-priority task while the top-priority one sat untouched. With it, closing T1 unblocked T2 and T5, and bv routed agents to them. T4 still waits on T2.",
        "Both runs get the same four agents, six tasks, and amount of time. Without the core loop, 3 tasks finish, 1 merge conflict happens, and 12.6k tokens go to blocked work. With it, 5 tasks finish with no conflicts, and T4 starts now that T2 is done.",
      ]}
    />
  );
}
