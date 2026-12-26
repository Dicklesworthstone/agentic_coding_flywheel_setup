"use client";

import { BookOpen, Code, Eye, FileText, Layers, Radio, Rocket, ShieldCheck } from "lucide-react";
import { Fragment } from "react";
import { Exhibit, round, Stack, useSteps, vars } from "@/components/complete-guide/exhibit";
import { COMPLETE_GUIDE_MODELS } from "@/lib/complete-guide";
import { spectrumRgb } from "@/lib/utils";
import styles from "./human-agent-timeline.module.css";

/** Wrap a tool list only at spaces, so hyphenated model names or flags like
 *  `--robot-triage` never split at their hyphens. */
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

type Lane = "you" | "agents" | "both";

const LEAD = COMPLETE_GUIDE_MODELS.leadPlanner.replace(/^Claude /, "");

const STAGES = [
  {
    label: "Create the plan",
    lane: "you",
    icon: FileText,
    who: "You",
    what: "Have a lead planner write the plan and two other model families write competing ones, then have the lead merge them into a single strong design document.",
    tools: `${LEAD} (lead), ${COMPLETE_GUIDE_MODELS.gptPro}, ${COMPLETE_GUIDE_MODELS.openaiPlanner}, ${COMPLETE_GUIDE_MODELS.antigravity}`,
    insight: "The plan and the beads are where most of your time and thinking go. No code yet.",
  },
  {
    label: "Convert to beads",
    lane: "you",
    icon: Layers,
    who: "You, via the lead",
    what: "Tell the lead planner to create beads from the plan, with dependencies. Then have it polish them 8–10 times.",
    tools: `${COMPLETE_GUIDE_MODELS.leadPlannerSurface} (${LEAD}) with br`,
    insight: "You prompt the agent. The agent runs the br commands.",
  },
  {
    label: "Write AGENTS.md",
    lane: "you",
    icon: BookOpen,
    who: "You",
    what: "Finish the operating manual before launch: agent behavior rules, tool usage, and coordination protocol.",
    tools: "Your editor, plus br agents --add",
    insight: "Every agent reads this file on startup. After compaction, you tell it to reread the file instead of repeating instructions in chat.",
  },
  {
    label: "Launch agents",
    lane: "you",
    icon: Rocket,
    who: "You",
    what: "Start 2–4 agent sessions one at a time and give each the marching orders prompt.",
    tools: "Terminal, tmux, or ntm",
    insight: "Same generic prompt every time, for every project.",
  },
  {
    label: "Claim and coordinate",
    lane: "agents",
    icon: Radio,
    who: "Agents, on their own",
    what: "Register with Agent Mail, discover peers, claim beads in br, reserve files, and announce what they’re working on.",
    tools: "Agent Mail (MCP), br, bv",
    insight: "You never type these commands. Agents do it because AGENTS.md tells them to.",
  },
  {
    label: "Implement and test",
    lane: "agents",
    icon: Code,
    who: "Agents, on their own",
    what: "Write code, run tests, do a fresh-eyes self-review, close the bead, release reservations, and pick the next one via bv.",
    tools: "br, bv, the project's tests",
    insight: "The bead carries all the context. The agent doesn’t need to ask you what to do.",
  },
  {
    label: "Tend the swarm",
    lane: "you",
    icon: Eye,
    who: "You, every 10–15 minutes",
    what: "Look for stuck beads, rescue confused agents by telling them to reread AGENTS.md, and add missing beads.",
    tools: "bv --robot-triage, br list, Agent Mail threads",
    insight: "A few minutes of checking, every 10–15 minutes.",
  },
  {
    label: "Review and harden",
    lane: "both",
    icon: ShieldCheck,
    who: "You direct, agents execute",
    what: "Send review prompts. Agents do random code exploration, cross-agent review, test coverage, and UI polish.",
    tools: "Your review prompts → agents’ code analysis",
    insight: "You decide when quality is high enough. Agents do the actual reviewing.",
  },
] as const satisfies readonly { lane: Lane; [key: string]: unknown }[];

const COUNT = STAGES.length;
const YOU = spectrumRgb(1);
const AGENTS = spectrumRgb(0);
const COLOURS: Record<Lane, string> = { you: YOU, agents: AGENTS, both: spectrumRgb(0.8) };
/** A lane's middle: down the picture when it lies across the page, across it on a phone. */
const ACROSS: Record<Lane, number> = { you: 0.27, agents: 0.77, both: 0.52 };
const DOWN: Record<Lane, number> = { you: 0.18, agents: 0.82, both: 0.5 };

/** The line from one stage to the next, in a picture 8 units long and 1 wide. */
const PIECES = STAGES.slice(0, -1).map((stage, i) => {
  const next = STAGES[i + 1];
  const draw = (where: Record<Lane, number>, isTall: boolean) => {
    const point = (along: number, across: number) => (isTall ? `${round(across * 100)} ${round(along * 100)}` : `${round(along * 100)} ${round(across * 100)}`);
    const [from, to] = [where[stage.lane], where[next.lane]];
    return `M${point(i + 0.5, from)} C${point(i + 1.02, from)} ${point(i + 0.98, to)} ${point(i + 1.5, to)}`;
  };
  return { wide: draw(ACROSS, false), tall: draw(DOWN, true), colour: COLOURS[next.lane] };
});

function Line({ shape, step }: { shape: "wide" | "tall"; step: number }) {
  return (
    <svg viewBox={shape === "wide" ? "0 0 800 100" : "0 0 100 800"} preserveAspectRatio="none" aria-hidden="true" className={shape === "wide" ? styles.wide : styles.narrow}>
      {PIECES.map((piece, i) => (
        <Fragment key={i}>
          <path className={styles.line} d={piece[shape]} />
          <path className={`${styles.line} ${styles.walked}`} data-on={i < step ? "" : undefined} style={{ stroke: `rgb(${piece.colour})` }} d={piece[shape]} />
        </Fragment>
      ))}
    </svg>
  );
}

const laneStyle = (lane: Lane) =>
  vars({
    "--c": COLOURS[lane],
    "--y": `${round(ACROSS[lane] * 13)}rem`,
    "--px": `${round(DOWN[lane] * 9)}rem`,
    "--ring-of": lane === "both" ? `linear-gradient(135deg, rgb(${YOU}), rgb(${AGENTS}))` : `linear-gradient(rgb(${COLOURS[lane]}), rgb(${COLOURS[lane]}))`,
  });

export function HumanAgentTimelineViz() {
  const { ref, step, pick } = useSteps({ count: COUNT, after: null });
  return (
    <Exhibit
      ref={ref}
      className={styles.exhibit}
      title="Who does what in the core loop"
      intro="You design the system and tend the swarm. Agents do the coordination work. Pick any step to see what it takes."
    >
      <div className={styles.lanes}>
        <Line shape="wide" step={step} />
        <Line shape="tall" step={step} />
        <span className={styles.lane} style={laneStyle("you")}>You</span>
        <span className={styles.lane} style={laneStyle("agents")}>Agents</span>
        {STAGES.map((stage, i) => {
          const Icon = stage.icon;
          return (
            <button key={stage.label} type="button" aria-pressed={i === step} onClick={() => pick(i)} style={{ ...laneStyle(stage.lane), ...vars({ "--i": i }) }}>
              <span aria-hidden="true" data-both={stage.lane === "both" ? "" : undefined} className={styles.dot}>
                <Icon />
              </span>
              <span>{stage.label}</span>
            </button>
          );
        })}
      </div>
      <Stack shown={step} className={styles.words}>
        {STAGES.map((stage) => (
          <div key={stage.label} className="grid gap-x-14 gap-y-5 lg:grid-cols-[minmax(0,20rem)_minmax(0,1fr)]" style={vars({ "--c": COLOURS[stage.lane] })}>
            <div>
              <h4>{stage.label}</h4>
              <p>{stage.who}</p>
            </div>
            <div>
              <p data-what>{stage.what}</p>
              <p data-insight>{stage.insight}</p>
              <dl>
                <dt>With</dt>
                <dd>
                  <WordsKeptWhole text={stage.tools} />
                </dd>
              </dl>
            </div>
          </div>
        ))}
      </Stack>
    </Exhibit>
  );
}
