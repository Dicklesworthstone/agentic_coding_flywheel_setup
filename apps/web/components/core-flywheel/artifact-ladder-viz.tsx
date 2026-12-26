"use client";

import { AutoToggle, Exhibit, lit, round, Stack, useSteps, vars } from "@/components/complete-guide/exhibit";
import styles from "./artifact-ladder.module.css";

const STAGES = [
  {
    label: "Raw idea",
    meaning: "A rough description. You know the goal but have not designed the system yet.",
    next: "Turn it into a serious markdown plan.",
  },
  {
    label: "Markdown plan",
    meaning: "A design document. Workflows, constraints, and architecture are visible.",
    next: "Convert it into beads.",
  },
  {
    label: "Bead graph",
    meaning: "Encoded, executable work. Dependencies and boundaries are explicit.",
    next: "Polish it 8-10 times, then ask bv what matters next.",
  },
  {
    label: "Ready bead",
    meaning: "An unblocked bead. All its dependencies are closed, so it can start now.",
    next: "Claim it in br and reserve its files in Agent Mail.",
  },
  {
    label: "Claimed bead",
    meaning: "A bead in progress, with an owner the whole swarm can see.",
    next: "Implement, test, and post progress in its thread.",
  },
  {
    label: "Completed bead",
    meaning: "A closed bead. The graph has changed, and beads that waited on it may now be ready.",
    next: "Ask bv for the next best ready bead.",
  },
] as const;

const COUNT = STAGES.length;
const place = (i: number) => i / (COUNT - 1);

/* ------------------------------------------------------------- The pieces */

/** The beads of the graph, left to right in the order they can be done. */
const BEADS = [
  [48, 78], [40, 222], [122, 40], [118, 150], [126, 258],
  [200, 98], [204, 206], [282, 46], [286, 152], [280, 256], [360, 100], [362, 204],
] as const;
const EDGES = [
  [0, 2], [0, 3], [1, 3], [1, 4], [2, 5], [3, 5], [3, 6], [4, 6], [5, 7], [5, 8], [6, 8], [6, 9], [7, 10], [8, 10], [8, 11], [9, 11],
] as const;
/** The bead the story is about, what had to be closed before it, and what waits for it. */
const HERO = 5;
const BEFORE = new Set([0, 1, 2, 3]);
const AFTER = new Set([7, 8]);

const PER_BEAD = 4;
const PIECES = BEADS.length * PER_BEAD;

/** Always the same "random" number for the same piece. */
const chance = (seed: number) => {
  const x = Math.sin(seed * 127.1 + 311.7) * 43758.5453;
  return x - Math.floor(x);
};

/** Words on a page: six to a line, each as wide as a word. */
const WORDS = Array.from({ length: PIECES }, (_, i) => 18 + chance(i + 50) * 20);
const wordAt = (i: number) => {
  const line = Math.floor(i / 6);
  let x = 104;
  for (let j = line * 6; j < i; j++) x += WORDS[j] + 7;
  return { x: x + WORDS[i] / 2, y: 52 + line * 28 };
};

interface Form {
  x: number;
  y: number;
  /** Width and height, in units of the picture. */
  w: number;
  h: number;
  /** How bright it is, from 0, which can't be seen at all, to 1. */
  light: number;
}

function form(piece: number, stage: number): Form {
  if (stage === 0) {
    const angle = chance(piece) * Math.PI * 2;
    const reach = Math.sqrt(chance(piece + 100));
    const size = 5 + chance(piece + 200) * 11;
    return { x: 200 + Math.cos(angle) * reach * 135, y: 150 + Math.sin(angle) * reach * 100, w: size, h: size, light: 0.3 + chance(piece + 300) * 0.65 };
  }
  if (stage === 1) {
    const { x, y } = wordAt(piece);
    // The first line is the heading, and every line keeps within the margins.
    if (x + WORDS[piece] / 2 > 300 || (piece < 6 && piece > 2)) return { x, y, w: 4, h: 4, light: 0 };
    return { x, y, w: WORDS[piece], h: piece < 6 ? 11 : 6, light: piece < 6 ? 1 : 0.75 };
  }
  const bead = Math.floor(piece / PER_BEAD);
  const [x, y] = BEADS[bead];
  // The pieces of a bead lie on top of each other, so only one of them has to be seen.
  const isTop = piece % PER_BEAD === 0;
  const size = bead === HERO && stage > 2 ? 46 : stage === 5 && AFTER.has(bead) ? 30 : 22;
  const light = stage === 2 ? 1 : bead === HERO ? 1 : BEFORE.has(bead) ? 0.5 : stage === 5 && AFTER.has(bead) ? 0.95 : 0.2;
  return { x, y, w: size, h: size, light: isTop ? light : 0 };
}

const FORMS = STAGES.map((_, stage) => Array.from({ length: PIECES }, (_, piece) => form(piece, stage)));

function Picture({ stage }: { stage: number }) {
  const [heroX, heroY] = BEADS[HERO];
  const on = (when: boolean) => (when ? "" : undefined);
  return (
    <div className={styles.picture} style={lit(place(stage))}>
      <svg viewBox="0 0 400 300" aria-hidden="true">
        <defs>
          <radialGradient id="ladder-halo">
            <stop offset="0" stopColor="rgb(var(--c))" stopOpacity="0.75" />
            <stop offset="1" stopColor="rgb(var(--c))" stopOpacity="0" />
          </radialGradient>
        </defs>
        <rect data-on={on(stage === 1)} className={styles.sheet} x="78" y="18" width="244" height="264" rx="14" />
        {EDGES.map(([from, to]) => {
          const isWaiting = from === HERO && stage === 5;
          return (
            <line
              key={`${from}-${to}`}
              data-on={on(stage > 1)}
              className={styles.edge}
              style={vars({ "--full": stage === 2 ? 0.55 : isWaiting ? 1 : 0.2 })}
              x1={BEADS[from][0]}
              y1={BEADS[from][1]}
              x2={BEADS[to][0]}
              y2={BEADS[to][1]}
            />
          );
        })}
        <circle data-on={on(stage > 2)} className={styles.halo} cx={heroX} cy={heroY} r="78" />
        <g className={stage === 0 ? styles.cloud : undefined}>
          {FORMS[stage].map(({ x, y, w, h, light }, i) => (
            <rect
              key={i}
              className={styles.piece}
              x="-0.5"
              y="-0.5"
              width="1"
              height="1"
              rx={round(Math.min(0.5, h / w / 2))}
              ry="0.5"
              style={{
                ...vars({ "--wait": `${round(chance(i + 400) * 0.22)}s`, "--light": `${round(light * 100)}%` }),
                transform: `translate(${round(x, 1)}px, ${round(y, 1)}px) scale(${round(w, 1)}, ${round(h, 1)})`,
                opacity: light ? 1 : 0,
              }}
            />
          ))}
        </g>
        <circle data-on={on(stage === 4)} className={styles.owner} cx={heroX} cy={heroY} r="33" strokeDasharray="164 44" transform={`rotate(-60 ${heroX} ${heroY})`} />
        <path data-on={on(stage === 5)} className={styles.done} d={`M${heroX - 10} ${heroY + 1} l7 8 l13 -16`} />
      </svg>
    </div>
  );
}

/* ------------------------------------------------------------- The exhibit */

export function ArtifactLadderViz() {
  const { ref, ...steps } = useSteps({ count: COUNT, every: 3200 });
  return (
    <Exhibit
      ref={ref}
      title="The same work, six forms"
      intro="From a rough idea to finished code. At every step you hold something else, and there’s one thing to do with it."
      controls={<AutoToggle name="Auto-Play" steps={steps} />}
    >
      <div className="grid items-center gap-x-14 gap-y-8 lg:grid-cols-[minmax(0,1.15fr)_minmax(0,1fr)]">
        <Picture stage={steps.step} />
        <Stack shown={steps.step}>
          {STAGES.map((stage, i) => (
            <div key={stage.label} className={styles.words} style={lit(place(i))}>
              <h4>{stage.label}</h4>
              <p>{stage.meaning}</p>
              <p>
                <b>What you do with it</b>
                {stage.next}
              </p>
            </div>
          ))}
        </Stack>
      </div>
      <div role="group" aria-label="Forms of the work" className={styles.stairs}>
        {STAGES.map((stage, i) => (
          <button
            key={stage.label}
            type="button"
            aria-label={stage.label}
            aria-pressed={i === steps.step}
            onClick={() => steps.pick(i)}
            style={{ ...lit(place(i)), ...vars({ "--i": i }) }}
          >
            <b>{i + 1}</b>
            <span>{stage.label}</span>
          </button>
        ))}
      </div>
    </Exhibit>
  );
}
