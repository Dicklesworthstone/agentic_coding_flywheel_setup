"use client";

import { useState } from "react";
import { Choices, Exhibit, lit, Stack, WRONG } from "./exhibit";
import styles from "./plan-to-beads.module.css";

const LINES = [
  {
    name: "File upload",
    line: "Implement multipart file upload for PDFs and markdown.",
    implies: "Seems simple, but it implies chunking large files, tracking parse status, and capping retries.",
  },
  {
    name: "Search indexing",
    line: "Documents must be embedded and stored in the vector database.",
    implies: "Cannot happen synchronously. Requires a background queue and an embeddings provider.",
  },
  {
    name: "Failure dashboard",
    line: "Admins need a way to see files that failed processing.",
    implies: "Depends on the parse status and error states that the upload bead records.",
  },
  {
    name: "Authentication",
    line: "System is internal only. Use SSO.",
    implies:
      "Not a bead of its own, so no bead waits on it. Each bead checks the SSO session on the endpoints it adds.",
  },
  {
    name: "E2E testing",
    line: "Critical paths must have Playwright coverage.",
    implies:
      "Not a separate bead at the end. Each bead that builds a user path carries the Playwright tests for that path.",
  },
  {
    name: "Semantic search",
    line: "Implement semantic search using the PGVector embeddings we just generated.",
    implies:
      "Reads the embeddings that indexing writes, so it shares a bead with indexing. That bead waits for br-101 to produce parsed documents.",
  },
  {
    name: "Recovery controls",
    line: "Admins can requeue failed files from the dashboard.",
    implies:
      "Requeue has to be safe to run twice and has to leave an audit trail. The thin bead leaves both out.",
  },
  {
    name: "Failure-case tests",
    line: "Every part needs tests for bad input and failure paths.",
    implies: "Each bead lists its own failure cases, so its tests are written with the code instead of at the end.",
  },
] as const;
type Concept = (typeof LINES)[number]["name"];

const BEADS: readonly {
  id: string;
  title: string;
  after?: string;
  thin: string;
  risk: string;
  /** Each part of the rich version, and the lines of the plan it carries. */
  parts: readonly { name: string; says: string; carries: readonly Concept[] }[];
}[] = [
  {
    id: "br-101",
    title: "Document upload API",
    thin: "Build upload flow",
    risk: "Fresh agents still have to guess retry policy, file constraints, and observability.",
    parts: [
      {
        name: "Outcome",
        says: "Validate uploads, chunk large files, parse them, and emit ingestion telemetry.",
        carries: ["File upload"],
      },
      {
        name: "Acceptance",
        says: "Require an SSO session, reject malware, cap retries, and persist parse status for every file.",
        carries: ["File upload", "Authentication"],
      },
      {
        name: "Tests",
        says: "Fixture matrix for malformed PDFs, retry exhaustion, and upload resume edge cases.",
        carries: ["Failure-case tests"],
      },
    ],
  },
  {
    id: "br-102",
    title: "Search index and query UX",
    after: "br-101",
    thin: "Implement search",
    risk: "Query semantics, ranking behavior, and match explanations are underspecified.",
    parts: [
      {
        name: "Indexing",
        says: "Embed parsed documents on a background queue and store the vectors in PGVector.",
        carries: ["Search indexing"],
      },
      {
        name: "Query UX",
        says: "Serve ranked results only to SSO sessions and show in the UI why each one matched.",
        carries: ["Semantic search", "Authentication"],
      },
      {
        name: "Tests",
        says: "Unit tests for typo tolerance, empty results, and stale index warnings, plus a Playwright run from upload to first search result.",
        carries: ["Failure-case tests", "E2E testing"],
      },
    ],
  },
  {
    id: "br-103",
    title: "Ingestion failure dashboard",
    after: "br-101",
    thin: "Add admin dashboard",
    risk: "Without context, an agent may build a dashboard that shows failures but gives operators no way to recover from them.",
    parts: [
      {
        name: "Outcome",
        says: "Show failed ingestions, stalled jobs, and per-file parse diagnostics in one view.",
        carries: ["Failure dashboard"],
      },
      {
        name: "Recovery path",
        says: "Let SSO admins requeue files safely, with audit trails and blast-radius summaries before retry.",
        carries: ["Recovery controls", "Authentication"],
      },
      {
        name: "Tests",
        says: "Playwright coverage for retry, audit logging, and incorrect operator input during incident handling.",
        carries: ["E2E testing", "Failure-case tests"],
      },
    ],
  },
];

const KINDS = [{ name: "Thin beads", rgb: WRONG }, { name: "Context-rich beads" }];
const SUMS = [
  {
    ready: 46,
    readyNote: "The titles carry over, but the operational details are lost. Fresh agents have to rediscover requirements during implementation.",
    open: BEADS.reduce((total, bead) => total + bead.parts.length, 0),
    openNote: "Missing context must be rediscovered during implementation.",
  },
  {
    ready: 94,
    readyNote: "Each bead carries the why, what, failure modes, and verification plan needed to execute, so fresh agents don’t make up architecture or quietly drop requirements.",
    open: 1,
    openNote: "Most architecture decisions were already made in the plan.",
  },
];

export function PlanToBeadsViz() {
  const [kind, setKind] = useState(1);
  const [chosen, setChosen] = useState(0);
  const colour = lit(chosen / (LINES.length - 1));
  return (
    <Exhibit
      title="Where each line of the plan ends up"
      intro="Pick a line of the plan and see which beads carry it. Whatever a thin bead leaves out, agents have to guess."
      controls={<Choices label="How much the beads say" options={KINDS} chosen={kind} onChoose={setKind} />}
    >
      <div className={styles.sides}>
        <div>
          <h4>Human plan</h4>
          <div role="group" aria-label="Lines of the plan" className={styles.lines}>
            {LINES.map((line, i) => (
              <button key={line.name} type="button" aria-pressed={i === chosen} onClick={() => setChosen(i)} style={lit(i / (LINES.length - 1))}>
                {line.name}
              </button>
            ))}
          </div>
          <Stack shown={chosen} className={styles.line}>
            {LINES.map((line, i) => (
              <div key={line.name} style={lit(i / (LINES.length - 1))}>
                <q>- {line.line}</q>
                <p>{line.implies}</p>
              </div>
            ))}
          </Stack>
        </div>
        <div>
          <h4>The beads made from it</h4>
          <div className={styles.first} style={colour}>
            {BEADS.map((bead) => (
              <article key={bead.id} className={styles.bead}>
                <h5>
                  <span>{bead.id}</span>
                  {bead.title}
                  {bead.after && <small>after {bead.after}</small>}
                </h5>
                <Stack shown={kind}>
                  <div className={styles.thin}>
                    <p>{bead.thin}</p>
                    <p>{bead.risk}</p>
                    {/* What the rich version has here. */}
                    <ul>
                      {bead.parts.map((part) => (
                        <li key={part.name} data-lit={part.carries.includes(LINES[chosen].name) ? "" : undefined}>
                          {part.name} <span>left to guess</span>
                        </li>
                      ))}
                    </ul>
                  </div>
                  <div>
                    {bead.parts.map((part) => (
                      <p key={part.name} data-lit={part.carries.includes(LINES[chosen].name) ? "" : undefined} className={styles.part}>
                        <b>{part.name}</b>
                        <span>{part.says}</span>
                      </p>
                    ))}
                  </div>
                </Stack>
              </article>
            ))}
          </div>
        </div>
      </div>
      <Stack shown={kind}>
        {SUMS.map((sum, i) => (
          <div key={sum.ready} className={styles.sums}>
            <div data-bad={i ? undefined : ""}>
              <p>
                <b>{sum.ready}%</b>
                <span>ready to be worked on</span>
              </p>
              <p>{sum.readyNote}</p>
            </div>
            <div data-bad={i ? undefined : ""}>
              <p>
                <b>{sum.open}</b>
                <span>{sum.open === 1 ? "unanswered question" : "unanswered questions"}</span>
              </p>
              <p>{sum.openNote}</p>
            </div>
          </div>
        ))}
      </Stack>
    </Exhibit>
  );
}
