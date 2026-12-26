"use client";

import { spectrumRgb } from "@/lib/utils";
import { WRONG } from "./exhibit";
import { type Bar, TwoRuns } from "./two-runs";

const bootAt = (from: number): Bar => ({ what: "Starting", from, lasts: 1, kind: "ready" });

export function SwarmExecutionViz() {
  return (
    <TwoRuns
      title="Don’t start them all at once"
      intro="Start four agents together, and they all pile onto the same bead. Start them a few moments apart, and each one claims a bead no one else is reaching for."
      counts={["beads done", "conflicts", "units idle"]}
      runs={[
        {
          title: "Thundering herd",
          colour: WRONG,
          agents: [
            [bootAt(0), { what: "br-201", from: 1, lasts: 2, isDone: true }],
            [bootAt(0), { what: "locked out", from: 1, lasts: 2, kind: "lost" }, { what: "br-203", from: 3, lasts: 2 }],
            [bootAt(0), { what: "locked out", from: 1, lasts: 3, kind: "lost" }, { what: "br-204", from: 4, lasts: 1 }],
            [bootAt(0), { what: "locked", from: 1, lasts: 1, kind: "lost" }, { what: "br-202", from: 2, lasts: 2, isDone: true }],
          ],
          tally: [["0/4", "0", "6"], ["0/4", "3", "22"], ["0/4", "3", "38"], ["1/4", "3", "44"], ["2/4", "3", "44"]],
          says: [
            "The swarm is synchronized before any useful work has started. Nothing is broken yet, but all four agents will reach the first claim at once.",
            "All four agents reach the ready queue together and try to claim the same bead. They are now competing for one lock on br-201.",
            "One agent wins. The rest spend their first real cycle retrying or waiting, and only A4 has fallen back to another bead.",
            "One bead is done, A2 has only now claimed another, and A3 is still stuck waiting on a lock. The time lost in the first round is gone for good.",
            "Throughput returns, but three agents spent the early phase negotiating for the same lock. Two beads are done, and the last one has barely started.",
          ],
        },
        {
          title: "Staggered start",
          colour: spectrumRgb(0),
          agents: [
            [bootAt(0), { what: "br-201", from: 1, lasts: 2, isDone: true }],
            [bootAt(1), { what: "br-202", from: 2, lasts: 2, isDone: true }],
            [bootAt(2), { what: "br-203", from: 3, lasts: 2 }],
            [bootAt(3), { what: "br-204", from: 4, lasts: 1 }],
          ],
          tally: [["0/4", "0", "2"], ["0/4", "0", "4"], ["0/4", "0", "8"], ["1/4", "0", "10"], ["2/4", "0", "12"]],
          says: [
            "Only A1 is starting. The other three are still queued, so there is nothing to contend over yet.",
            "A1 reaches the first bead before anyone else is even ready to fight for it, and gets the lock on its first try.",
            "As A1 works, A2 claims an open bead and A3 starts. Each new agent takes a different bead, so no one waits on a lock.",
            "By the time A4 starts, br-201 is done and A3 has claimed br-203 without a conflict. Each agent goes straight to work on its own bead.",
            "Each agent’s first cycle went to a different bead. The staggered swarm had no lock conflicts at any phase.",
          ],
        },
      ]}
    />
  );
}
