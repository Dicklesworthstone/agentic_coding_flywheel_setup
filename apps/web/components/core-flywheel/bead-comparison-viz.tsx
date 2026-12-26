"use client";

import { useState } from "react";
import { Choices, Exhibit, lit, Stack } from "@/components/complete-guide/exhibit";
import styles from "./bead-comparison.module.css";

interface Example {
  name: string;
  weak: string;
  /** What each part of the strong version tells an agent, and its words. */
  strong: { says: string; lines: string[]; isInWeak?: boolean }[];
  insight: string;
}

const EXAMPLES: Example[] = [
  {
    name: "Plan bullet",
    weak: "Add auth",
    strong: [
      { says: "Scope", lines: ["Internal-only auth gates every note and note-metadata surface."] },
      {
        says: "Constraints",
        lines: [
          "Unauthorized users must never see content, filenames, tags, or timestamps.",
          "Admin review routes require explicit permission checks…",
        ],
      },
      { says: "Tests", lines: ["…and should be covered by e2e tests for allowed and denied access."] },
    ],
    insight:
      "“Add auth” names a topic. The strong version says what auth must gate, what unauthorized users must never see, and which e2e tests prove it.",
  },
  {
    name: "Bead",
    weak: "br-204: Improve search",
    strong: [
      { says: "Title", lines: ["br-204: Search result filtering and sorting"], isInWeak: true },
      {
        says: "Context",
        lines: ["The search index exists, but users still cannot filter by tag or date or choose relevance vs recency sorting."],
      },
      { says: "Dependencies", lines: ["br-201: search index and query path (closed)"] },
      { says: "Task", lines: ["Implement filter controls plus sort selection and connect them to the existing query path."] },
      {
        says: "Done when",
        lines: ["tag filter works", "date filter works", "relevance and recency sort both work", "empty states remain intelligible"],
      },
      { says: "Tests", lines: ["unit coverage for query-parameter mapping", "e2e coverage for filter and sort behavior"] },
    ],
    insight:
      "“Improve search” names a topic. The strong version gives the context, the bead it depends on, the task, a definition of done, and the tests.",
  },
];

export function BeadComparisonViz() {
  const [chosen, setChosen] = useState(0);
  return (
    <Exhibit
      title="A topic is not a task"
      intro="A weak artifact only names a topic. A strong one carries scope, constraints, and a test plan."
      controls={<Choices label="Example" options={EXAMPLES} chosen={chosen} onChoose={setChosen} />}
    >
      <Stack shown={chosen}>
        {EXAMPLES.map(({ name, weak, strong, insight }) => (
          <div key={name}>
            <div className={styles.pair}>
              <div className={styles.side}>
                <h4>Weak</h4>
                <p className={styles.weak}>{weak}</p>
                <div className={styles.missing}>
                  <p>What the agent has to guess:</p>
                  <ul>
                    {strong
                      .filter((part) => !part.isInWeak)
                      .map((part) => (
                        <li key={part.says}>{part.says}</li>
                      ))}
                  </ul>
                </div>
              </div>
              <div className={styles.side}>
                <h4>Strong</h4>
                <dl className={styles.says}>
                  {strong.map((part, i) => (
                    <div key={part.says} style={lit(i / (strong.length - 1))}>
                      <dt>{part.says}</dt>
                      {/* One dd, so the grid keeps it beside its name. */}
                      <dd>
                        {part.lines.map((line) => (
                          <p key={line}>{line}</p>
                        ))}
                      </dd>
                    </div>
                  ))}
                </dl>
              </div>
            </div>
            <div className={styles.takeaways}>
              <p className={styles.takeaway}>{insight}</p>
            </div>
          </div>
        ))}
      </Stack>
    </Exhibit>
  );
}
