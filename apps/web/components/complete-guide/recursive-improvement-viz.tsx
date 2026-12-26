"use client";

import { Exhibit, lit, Stack, useSteps, vars } from "./exhibit";
import styles from "./recursive-improvement.module.css";

const LAYERS = [
  {
    title: "Agent feedback forms",
    tagline: "Start here. No infrastructure needed.",
    description:
      "After an agent finishes using a tool in a real project, ask it to fill out a structured feedback survey. Feed that feedback to another agent working on the tool itself.",
    input: "One agent's opinion after using a tool.",
    mechanism:
      "Agent A uses tool, rates it 0-100 on multiple dimensions, suggests changes. Agent B working on the tool implements the fixes.",
    output: "Immediate, targeted fixes to the tool.",
    quality: 35,
    finding: "“The --format flag is confusing. I passed json three times before I saw that I needed jsonl.”",
    takeaway: "Layer 1 needs no infrastructure. You can do it today with any tool and two agent sessions.",
  },
  {
    title: "CASS-powered refinement",
    tagline: "Requires session logging.",
    description:
      "Mine session logs for patterns across many agents instead of relying on one agent's opinion. When 15 agents struggle with the same flag, the flag is the problem.",
    input: "10+ real sessions of tool usage via CASS.",
    mechanism:
      "Search CASS for clarifying questions, repeated mistakes, creative workarounds, and outright failures. Feed findings to a fresh agent that rewrites the skill.",
    output: "A skill rewrite that addresses the failure patterns found.",
    quality: 62,
    finding: "“Agents asked ‘do you mean X or Y?’ 23 times across 47 sessions. The skill's Step 3 is ambiguous.”",
    takeaway: "Layer 2 finds patterns that no single agent would notice in its own sessions.",
  },
  {
    title: "Skills that generate work",
    tagline: "The system proposes its own improvements.",
    description:
      "The idea-wizard skill examines a project and generates improvement ideas. The optimization skill finds bottlenecks. These skills create new beads. Agents implement them, the tools improve, and better tools make the skills more effective.",
    input: "Current project state and the existing bead graph.",
    mechanism:
      "The human curates which generated ideas are worth pursuing. The system decides what to work on next.",
    output: "New beads for the highest-value improvements.",
    quality: 84,
    finding:
      "“Idea-wizard generated 30 improvement ideas, winnowed to 5. The top pick (cache-oblivious indexing) improved throughput 4.2x.”",
    takeaway: "At Layer 3 the system also decides what to work on next. The human picks which of its ideas to pursue.",
  },
  {
    title: "Skills bundled with installers",
    tagline: "The skill improves before the user ever sees it.",
    description:
      "Each tool you ship includes a skill in its installer, refined through several CASS cycles before release. New users get the benefit of all the earlier refinement from their first session.",
    input: "A skill refined over several CASS cycles on your own agents' sessions.",
    mechanism:
      "The installer adds the skill automatically. The agent reads it and avoids the failure modes that the earlier CASS cycles found.",
    output: "A skill good enough that agents use the tool correctly the first time.",
    quality: 96,
    finding:
      "“Zero clarifying questions in 50 sessions run from a fresh install. Every agent used --format correctly because the skill now has an explicit example.”",
    takeaway:
      "At Layer 4 the refined skill ships inside the installer, so new users get the improvements without doing anything.",
  },
] as const;

const COUNT = LAYERS.length;
const place = (i: number) => i / (COUNT - 1);

export function RecursiveImprovementViz() {
  const { ref, step, pick } = useSteps({ count: COUNT, after: null });
  return (
    <Exhibit ref={ref} title="Each layer rests on the last" intro="Start with layer 1, and add the next one when you need it. Pick a layer to see how it works.">
      <div className="grid items-center gap-x-16 gap-y-6 lg:grid-cols-2">
        <div aria-hidden="true" className={styles.tower}>
          {LAYERS.map((layer, i) => (
            <div
              key={layer.title}
              data-on={i <= step ? "" : undefined}
              data-top={i === step ? "" : undefined}
              className={styles.plate}
              style={{ ...lit(place(i)), ...vars({ "--i": i }) }}
            />
          ))}
        </div>
        <div>
          <div role="group" aria-label="Layers of improvement" className={styles.layers}>
            {LAYERS.map((layer, i) => (
              <button key={layer.title} type="button" aria-pressed={i === step} onClick={() => pick(i)} style={lit(place(i))}>
                <b>{i + 1}</b>
                <span>{layer.title}</span>
              </button>
            ))}
          </div>
          <p className={styles.quality} style={{ ...lit(place(step)), ...vars({ "--full": `${LAYERS[step].quality}%` }) }}>
            Skill quality <i aria-hidden="true" /> {LAYERS[step].quality}%
          </p>
        </div>
      </div>
      <Stack shown={step} className={styles.words}>
        {LAYERS.map((layer, i) => (
          <div key={layer.title} style={lit(place(i))}>
            <h4>{layer.title}</h4>
            <p>{layer.tagline}</p>
            <p>{layer.description}</p>
            <dl>
              <div>
                <dt>What goes in</dt>
                <dd>{layer.input}</dd>
              </div>
              <div>
                <dt>How it works</dt>
                <dd>{layer.mechanism}</dd>
              </div>
              <div>
                <dt>What comes out</dt>
                <dd>{layer.output}</dd>
              </div>
              <div className="lg:col-span-2">
                <dt>An example finding</dt>
                <dd>{layer.finding}</dd>
              </div>
              <div>
                <dt>What it gets you</dt>
                <dd>{layer.takeaway}</dd>
              </div>
            </dl>
          </div>
        ))}
      </Stack>
    </Exhibit>
  );
}
