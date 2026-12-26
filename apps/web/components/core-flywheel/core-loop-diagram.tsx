"use client";

import type { LucideIcon } from "lucide-react";
import { CheckCircle, Code, Compass, FileText, GitBranch, Lightbulb, Mail } from "lucide-react";
import { Fragment, useState } from "react";
import { AutoToggle, Exhibit, lit, round, Stack, useSteps, vars } from "@/components/complete-guide/exhibit";
import { Slab } from "@/components/ui/slab";
import { spectrumRgb } from "@/lib/utils";
import styles from "./core-loop.module.css";

/** Wrap a command only at spaces, so flags like `--title` or IDs like
 *  `br-123` never split at their hyphens. */
function WordsKeptWhole({ text }: { text: string }) {
  return (
    <>
      {text.split(" ").map((word, i) => (
        <Fragment key={i}>
          {i > 0 && " "}
          <span className="whitespace-nowrap">{word}</span>
        </Fragment>
      ))}
    </>
  );
}

interface Stage {
  label: string;
  description: string;
  icon: LucideIcon;
  artifact: string;
  command: string;
  tip: string;
}

const STAGES: readonly Stage[] = [
  {
    label: "Plan",
    description: "A lead planner writes and refines the markdown plan, blending in other models' plans.",
    icon: FileText,
    artifact: "Markdown plan",
    command: "Lead plans, rivals compete, lead merges",
    tip: "Planning tokens are far cheaper than implementation tokens.",
  },
  {
    label: "Encode",
    description: "Convert the plan into beads with dependencies using br, then polish them.",
    icon: GitBranch,
    artifact: "Bead graph",
    command: "br create --title '...' --type task --priority 1",
    tip: "Beads are executable memory: detailed enough that agents rarely need to reopen the plan.",
  },
  {
    label: "Triage",
    description: "bv ranks the ready beads and points each agent at the most useful one.",
    icon: Compass,
    artifact: "Ranked recommendations",
    command: "bv --robot-triage",
    tip: "Agents use only --robot-* flags. Bare bv opens an interactive TUI that stalls them.",
  },
  {
    label: "Coordinate",
    description: "Claim the bead in br, then reserve files and announce it in Agent Mail.",
    icon: Mail,
    artifact: "Claim, thread and reservation",
    command: "br update br-123 --claim",
    tip: "Use the bead ID everywhere: thread_id, [br-123] subject prefix, reservation reason.",
  },
  {
    label: "Implement",
    description: "Code, test, and review with fresh eyes.",
    icon: Code,
    artifact: "Code and tests",
    command: "Fresh-eyes review after each bead",
    tip: "Force a mode switch from writing to adversarial reading.",
  },
  {
    label: "Close",
    description: "Close the bead, release reservations, ask bv what’s next.",
    icon: CheckCircle,
    artifact: "Updated graph",
    command: "br close br-123 --reason 'commit a1b2c3d; test: …'",
    tip: "Closing a bead can unblock others, so bv may recommend something different next time.",
  },
];

const COUNT = STAGES.length;
const place = (i: number) => i / (COUNT - 1);
/** Round the rim from the first lamp and back to it. */
const STOPS = [...STAGES.map((_, i) => `rgb(${spectrumRgb(place(i))}) ${i * 60}deg`), `rgb(${spectrumRgb(0)}) 360deg`].join(", ");
const angleOf = (i: number) => ((i * 60 - 90) * Math.PI) / 180;
const at = (i: number) => ({ x: Math.cos(angleOf(i)), y: Math.sin(angleOf(i)) });

export function CoreLoopDiagram() {
  const { ref, ...steps } = useSteps({ count: COUNT, every: 3400 });
  const { step } = steps;

  // The beam takes the short way round, so it needs to know how often it's been round.
  const [beam, setBeam] = useState({ step: 0, sixths: 0 });
  if (beam.step !== step) {
    const by = (step - beam.step + COUNT) % COUNT;
    setBeam({ step, sixths: beam.sixths + (by > COUNT / 2 ? by - COUNT : by) });
  }

  return (
    <Exhibit
      ref={ref}
      title="Once around the loop"
      intro={
        <>
          Every bead that closes changes the graph, so what bv recommends next always fits where the
          project is now. Pick a stage to see what happens there.
        </>
      }
      controls={<AutoToggle name="Auto-Tour" steps={steps} />}
    >
      <div className="grid items-center gap-x-16 gap-y-10 lg:grid-cols-[minmax(0,1.05fr)_minmax(0,1fr)]">
        <div>
          <div className={styles.wheel} style={{ ...lit(place(step)), ...vars({ "--stops": STOPS }) }}>
            <div aria-hidden="true" className={styles.glow} />
            <div aria-hidden="true" className={styles.rim} />
            <div aria-hidden="true" className={styles.beam} style={vars({ "--turn": `${beam.sixths * 60}deg` })} />
            <svg viewBox="0 0 400 400" role="img" aria-label="Core loop diagram with six stages arranged in a circle">
              {steps.isStill ? (
                <circle cx={round(200 + at(step).x * 100)} cy={round(200 + at(step).y * 100)} r={4} fill="#fff" fillOpacity={0.8} />
              ) : (
                <g className={styles.comet}>
                  {/* A light that never stops going round, with its tail behind it. */}
                  {[0, 1, 2, 3, 4, 5, 6, 7].map((i) => (
                    <circle
                      key={i}
                      cx={round(200 + Math.cos(-i * 0.05) * 137)}
                      cy={round(200 + Math.sin(-i * 0.05) * 137)}
                      r={round(5.5 - i * 0.55)}
                      fill="#fff"
                      opacity={round(0.95 - i * 0.12)}
                    />
                  ))}
                </g>
              )}
            </svg>
            <div aria-hidden="true" className={styles.number}>
              {STAGES.map((stage, i) => (
                <div key={stage.label} data-shown={i === step ? "" : undefined}>
                  <Slab rgb={spectrumRgb(place(i))}>{String(i + 1)}</Slab>
                </div>
              ))}
            </div>
            {STAGES.map((stage, i) => {
              const { x, y } = at(i);
              const Icon = stage.icon;
              const where = { ...lit(place(i)), ...vars({ "--x": x.toFixed(4), "--y": y.toFixed(4), "--side": y > 0.1 ? 1 : -1 }) };
              return (
                <Fragment key={stage.label}>
                  <button
                    type="button"
                    aria-label={`Go to stage: ${stage.label}`}
                    aria-pressed={i === step}
                    onClick={() => steps.pick(i)}
                    className={styles.lamp}
                    style={where}
                  >
                    <Icon aria-hidden="true" />
                  </button>
                  <span aria-hidden="true" data-on={i === step ? "" : undefined} className={styles.name} style={where}>
                    {stage.label}
                  </span>
                </Fragment>
              );
            })}
          </div>
        </div>

        <Stack shown={step}>
          {STAGES.map((stage, i) => (
            <div key={stage.label} className={styles.stage} style={lit(place(i))}>
              <h4>{stage.label}</h4>
              <p>{stage.description}</p>
              <dl>
                <div>
                  <dt>What you get</dt>
                  <dd>{stage.artifact}</dd>
                </div>
                <div>
                  <dt>{/^(br|bv) /.test(stage.command) ? "The command" : "How it goes"}</dt>
                  <dd data-command={/^(br|bv) /.test(stage.command) ? "" : undefined}>
                    <WordsKeptWhole text={stage.command} />
                  </dd>
                </div>
              </dl>
              <p>
                <Lightbulb aria-hidden="true" />
                {stage.tip}
              </p>
            </div>
          ))}
        </Stack>
      </div>
    </Exhibit>
  );
}
