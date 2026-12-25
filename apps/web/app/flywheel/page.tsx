import { ArrowRight, ArrowUpRight } from "lucide-react";
import Link from "next/link";
import type { CSSProperties } from "react";
import { toolPagePath } from "@/app/learn/tools/[tool]/tool-data";
import styles from "@/components/flywheel.module.css";
import { FlywheelMap, FlywheelRelay, type MapTool } from "@/components/flywheel-visualization";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { InstallCommand } from "@/components/home/install-command";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { WHEEL_TOOLS } from "@/components/home/wheel-tools";
import { PageLink } from "@/components/page-link";
import { CopyButton } from "@/components/ui/copy-button";
import { Rich } from "@/components/ui/rich-text";
import {
  type AgentPrompt,
  agentPrompts,
  type FlywheelTool,
  flywheelTools,
  flywheelTotalStarsLabel,
  synergyExplanations,
  workflowScenarios,
} from "@/lib/flywheel";
import { manifestModules } from "@/lib/generated/manifest-modules";
import { getToolHex, shortIdToModuleId } from "@/lib/manifest-adapter";

const vars = (values: Record<`--${string}`, string | number>) => values as CSSProperties;

/* ----------------------------------------------------------------------- Data */

/** BR is the other half of BV, so it rides the inner track with the ten. */
const CORE = new Set<string>(["BR", ...WHEEL_TOOLS.map((tool) => tool.name)]);

function toMapTool(tool: FlywheelTool): MapTool {
  return {
    id: tool.id,
    short: tool.shortName,
    name: tool.name,
    tagline: tool.tagline,
    hex: getToolHex(tool.id, tool.shortName),
    core: CORE.has(tool.shortName),
    links: tool.connectsTo.map((id) => ({ id, text: tool.connectionDescriptions[id] ?? "" })),
    incoming: flywheelTools
      .filter((other) => other.connectsTo.includes(tool.id) && !tool.connectsTo.includes(other.id))
      .map((other) => other.id),
    page: toolPagePath(tool.id),
    repo: tool.href,
    stars: tool.stars ?? 0,
    install: tool.installCommand ?? "",
  };
}

/** The core tools spread evenly round the wheel, with everything else between them. */
function inWheelOrder(tools: MapTool[]): MapTool[] {
  const core = tools.filter((tool) => tool.core);
  const others = tools.filter((tool) => !tool.core);
  const slots = new Map(core.map((tool, i) => [Math.round((i * tools.length) / core.length), tool]));
  return tools.map((_, slot) => slots.get(slot) ?? others.shift()).filter((tool) => tool !== undefined);
}

const TOOLS = flywheelTools.map(toMapTool);
const WHEEL = inWheelOrder(TOOLS);
const toolById = new Map(TOOLS.map((tool) => [tool.id, tool]));
const lookUp = (id: string) => {
  const tool = toolById.get(id);
  if (!tool) throw new Error(`Unknown flywheel tool: ${id}`);
  return tool;
};

const LEGS = workflowScenarios.map((scenario) => ({
  ...scenario,
  steps: scenario.steps.map(({ tool, action, result }) => ({
    short: lookUp(tool).short,
    hex: lookUp(tool).hex,
    action,
    result,
  })),
}));

const PROMPT_HEX: Record<AgentPrompt["category"], string> = {
  exploration: "#22d3ee",
  review: "#a78bfa",
  improvement: "#f472d0",
  planning: "#4d9dff",
  execution: "#ffb04a",
};

const optIn = new Set(manifestModules.filter((module) => !module.enabledByDefault).map((module) => module.id));
const optInTools = TOOLS.filter((tool) => optIn.has(shortIdToModuleId[tool.id]));

const NUMBERS = ["No", "One", "Two", "Three", "Four", "Five", "Six", "Seven", "Eight", "Nine", "Ten"];
const inWords = (n: number) => NUMBERS[n] ?? String(n);

/* ----------------------------------------------------------------------- Page */

export default function FlywheelPage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <FlywheelMap tools={WHEEL} first="ntm">
          <h1 className={styles.heading}>
            <span>{TOOLS.length} tools.</span> <Spectrum>One wheel.</Spectrum>
          </h1>
          <p className={styles.lede}>
            I built each of these to fix something that kept slowing me down. The real speed comes
            from what they hand each other. Spin the wheel to see how it&apos;s wired.
          </p>
        </FlywheelMap>

        <section className={home.section} aria-labelledby="relay-title">
          <h2 id="relay-title" className={`${home.title} max-w-[60rem]`}>
            One finishes. <Spectrum>The next one starts.</Spectrum>
          </h2>
          <p className={home.lede}>
            {inWords(LEGS.length)} ways I chain them together. The commands are real, so take
            whatever looks useful.
          </p>
          <div className="mt-10 sm:mt-16">
            <FlywheelRelay legs={LEGS} />
          </div>
        </section>

        <section className={home.section} aria-labelledby="combos-title">
          <h2 id="combos-title" className={`${home.title} max-w-[60rem]`}>
            Put a few together and <Spectrum>they do more.</Spectrum>
          </h2>
          <div className={`${styles.combos} mt-12 sm:mt-16`}>
            {synergyExplanations.map((combo) => (
              <article key={combo.title} className={styles.combo}>
                <div aria-hidden="true" className={styles.lights}>
                  {combo.tools.map((id) => (
                    <span key={id} style={vars({ "--l": lookUp(id).hex })}>
                      <b>{lookUp(id).short}</b>
                    </span>
                  ))}
                </div>
                <div>
                  <h3>{combo.title}</h3>
                  <p>{combo.description}</p>
                  <p>
                    <Rich>{combo.example}</Rich>
                  </p>
                </div>
              </article>
            ))}
          </div>
        </section>

        <section className={home.section} aria-labelledby="why-title">
          <h2 id="why-title" className={`${home.title} max-w-[60rem]`}>
            Why they <Spectrum>fit together.</Spectrum>
          </h2>
          <ul className={`${story.facts} text-slate-300`}>
            <li>
              <b>One job each</b>
              Search, memory, messaging, approvals and bug scanning are all separate programs. Use
              one on its own, or all of them.
            </li>
            <li>
              <b>Made for agents</b>
              Most have a mode that prints JSON, so an agent can run one tool and feed the answer
              to the next.
            </li>
            <li>
              <b>Used every day</b>
              They come out of my own work, running several agents on several projects at once. When
              something gets in the way, I fix it.
            </li>
          </ul>
        </section>

        <section className={home.section} aria-labelledby="prompts-title">
          <h2 id="prompts-title" className={`${home.title} max-w-[60rem]`}>
            The prompts <Spectrum>I paste in.</Spectrum>
          </h2>
          <p className={home.lede}>
            {inWords(agentPrompts.length)} of them, word for word. None of them mention a particular
            project, so they work on yours too.
          </p>
          <div className={`${styles.prompts} mt-10 sm:mt-14`}>
            {agentPrompts.map((prompt) => (
              <article key={prompt.id} className={styles.prompt} style={vars({ "--c": PROMPT_HEX[prompt.category] })}>
                <h3>{prompt.title}</h3>
                <p>{prompt.whenToUse}</p>
                <blockquote>{prompt.prompt}</blockquote>
                <p className={styles.with}>
                  <span className="sr-only">Works well with</span>
                  {prompt.bestWith.map((id) => (
                    <span key={id} style={vars({ "--l": lookUp(id).hex })}>
                      <i aria-hidden="true" />
                      {lookUp(id).short}
                    </span>
                  ))}
                </p>
                <CopyButton text={prompt.prompt} label="Copy prompt" name={prompt.title} className={styles.copy} />
              </article>
            ))}
          </div>
        </section>

        <section className={home.section} aria-labelledby="index-title">
          <h2 id="index-title" className={`${home.title} max-w-[60rem]`}>
            All {TOOLS.length}, <Spectrum>by name.</Spectrum>
          </h2>
          <p className={home.lede}>
            Free, open source, and {flywheelTotalStarsLabel} GitHub stars between them. The one-line
            install brings all but {inWords(optInTools.length).toLowerCase()}:{" "}
            {new Intl.ListFormat("en").format(optInTools.map((tool) => tool.name))}. Add those yourself
            if you want them.
          </p>
          <ul className={`${styles.index} mt-10 sm:mt-14`}>
            {TOOLS.map((tool) => {
              const body = (
                <>
                  <b>
                    {tool.short}
                    {!tool.page && <ArrowUpRight aria-hidden="true" />}
                  </b>
                  <span>{tool.name}</span>
                  <span>{tool.tagline}</span>
                </>
              );
              return (
                <li key={tool.id} style={vars({ "--l": tool.hex })}>
                  {tool.page ? (
                    <Link href={tool.page} prefetch={false}>
                      {body}
                    </Link>
                  ) : (
                    <a href={tool.repo} target="_blank" rel="noopener noreferrer">
                      {body}
                    </a>
                  )}
                </li>
              );
            })}
          </ul>
        </section>

        <section className={story.finale} aria-labelledby="finale-title">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="finale-title" className={`${home.title} max-w-[52rem]`}>
            One command <Spectrum>sets it spinning.</Spectrum>
          </h2>
          <div className="mt-10 grid w-full max-w-[37.5rem] justify-items-center gap-4">
            <PageLink href="/wizard/os-selection" className={home.cta}>
              <span>
                Start the Wizard
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </PageLink>
            <InstallCommand />
            <p className="mt-2 text-slate-300">
              Want the method first?{" "}
              <PageLink href="/core-flywheel" className={home.link}>
                Read the core guide
              </PageLink>
            </p>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
