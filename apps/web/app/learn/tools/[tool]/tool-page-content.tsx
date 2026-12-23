import { ArrowRight, ArrowUpRight, Star } from "lucide-react";
import Link from "next/link";
import type { CSSProperties } from "react";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Footer } from "@/components/home/story";
import story from "@/components/home/story.module.css";
import { CodeBlock } from "@/components/ui/code-block";
import { Rich } from "@/components/ui/rich-text";
import { Slab } from "@/components/ui/slab";
import { type ManifestAgent, manifestAgents } from "@/lib/generated/manifest-web-index";
import { getLessonBySlug } from "@/lib/lessons";
import { getToolHex } from "@/lib/manifest-adapter";
import { type TldrFlywheelTool, tldrFlywheelTools, tldrJobs } from "@/lib/tldr-content";
import { cn, primaryColour } from "@/lib/utils";
import styles from "./tool.module.css";
import { TOOLS, type ToolCard, type ToolId, toolPagePath } from "./tool-data";

/* ----------------------------------------------------------------------- Data */

/** The agents I didn't write. Their facts come from the manifest, not from /tldr. */
const AGENTS: Partial<Record<ToolId, { moduleId: string; hex: string }>> = {
  "claude-code": { moduleId: "agents.claude", hex: "#ffb04a" },
  "codex-cli": { moduleId: "agents.codex", hex: "#34d399" },
  "antigravity-cli": { moduleId: "agents.antigravity", hex: "#22d3ee" },
  "gemini-cli": { moduleId: "agents.gemini", hex: "#6f9bff" },
};

/** Lessons that go by another name than the tool's page. */
const LESSON_SLUGS: Partial<Record<ToolId, string>> = {
  "claude-code": "agent-commands",
  "codex-cli": "agent-commands",
  "antigravity-cli": "agent-commands",
  ntm: "ntm-core",
  slb: "slb-case-study",
};

const pagePath = (id: ToolId) => `/learn/tools/${id}`;
const sentences = new Map(tldrJobs.flatMap((job) => job.tools.map((tool) => [tool.id, tool.sentence])));

/** What /tldr says about a tool. The Beads page covers two programs, br and then bv. */
function writeUps(id: ToolId): TldrFlywheelTool[] {
  return tldrFlywheelTools
    .filter((tool) => toolPagePath(tool.id) === pagePath(id))
    .sort((a, b) => Number(a.id === "bv") - Number(b.id === "bv"));
}

interface Partner {
  href: string;
  name: string;
  hex: string;
  text: string;
}

function toolLight(id: ToolId): { short: string; hex: string } {
  const agent = AGENTS[id];
  if (agent) return { short: TOOLS[id].quickCommand ?? id, hex: agent.hex };
  const [main] = writeUps(id);
  return main ? { short: main.shortName, hex: getToolHex(main.id, main.shortName) } : { short: id, hex: getToolHex(id, id) };
}

/** The tools it was built to work with, then any others worth a look. */
function partners(tool: ToolCard, about: TldrFlywheelTool[]): Partner[] {
  const found = new Map<string, Partner>();
  for (const { toolId, description } of about.flatMap((entry) => entry.synergies)) {
    const other = tldrFlywheelTools.find((entry) => entry.id === toolId);
    const href = toolPagePath(toolId) ?? `/tldr#${toolId}`;
    if (!other || href === pagePath(tool.id) || found.has(href)) continue;
    found.set(href, { href, name: other.shortName, hex: getToolHex(toolId, other.shortName), text: description });
  }
  for (const id of tool.relatedTools) {
    const href = pagePath(id);
    if (id === tool.id || found.has(href)) continue;
    const { short, hex } = toolLight(id);
    const [main] = writeUps(id);
    found.set(href, {
      href,
      name: AGENTS[id] ? TOOLS[id].title : short,
      hex,
      text: (main && sentences.get(main.id)) ?? TOOLS[id].tagline,
    });
  }
  return [...found.values()];
}

/* --------------------------------------------------------------------- Pieces */

function About({ entry, named }: { entry: TldrFlywheelTool; named: boolean }) {
  return (
    <>
      {named && (
        <h3 className={styles.which}>
          <code>{entry.cliName ?? entry.id}</code> {entry.name}
        </h3>
      )}
      <div className={styles.about}>
        <div className={styles.prose}>
          <p>
            <Rich>{entry.whatItDoes}</Rich>
          </p>
          <p>
            <Rich>{entry.whyItsUseful}</Rich>
          </p>
          <p>Built with {new Intl.ListFormat("en").format(entry.techStack)}.</p>
        </div>
        <ul className={styles.features}>
          {entry.keyFeatures.map((feature) => (
            <li key={feature}>
              <Rich>{feature}</Rich>
            </li>
          ))}
        </ul>
      </div>
    </>
  );
}

function AboutAgent({ agent, command }: { agent: ManifestAgent; command?: string }) {
  return (
    <div className={styles.about}>
      <div className={styles.prose}>
        <p>{agent.summary}</p>
      </div>
      <ul className={styles.features}>
        {agent.vendor && <li>Made by {agent.vendor}.</li>}
        {command && (
          <li>
            Type <code className={home.code}>{command}</code> to start it.
          </li>
        )}
        {agent.status === "legacy" ? (
          <li>The installer leaves it out now, unless you ask for it.</li>
        ) : (
          <>
            <li>
              Sign in with <code className={home.code}>{agent.auth}</code>.
            </li>
            <li>The installer sets it up for you.</li>
          </>
        )}
      </ul>
    </div>
  );
}

const DCG_REMOVAL = `# Remove hook only
dcg uninstall

# Remove the hook and dcg's config directory (binary stays)
dcg uninstall --purge

# Verify removal
dcg doctor

# Full removal: run uninstall.sh from a local dcg checkout you trust
bash ./uninstall.sh`;

function RemoveDcg() {
  return (
    <section className={home.section} aria-labelledby="remove">
      <h2 id="remove" className={`${home.title} max-w-[60rem]`}>
        Changed your mind? <span className={home.spectrum}>Take it out.</span>
      </h2>
      <div className={styles.about}>
        <div className={styles.prose}>
          <p>
            You can remove only the hook, the hook and its config, or all of DCG with its uninstall
            script.
          </p>
          <p>
            While the binary is still installed, <code className={home.code}>dcg install</code> turns
            the hook back on.
          </p>
        </div>
        <CodeBlock code={DCG_REMOVAL} />
      </div>
    </section>
  );
}

/* ----------------------------------------------------------------------- Page */

export function ToolPageContent({ tool }: { tool: ToolCard }) {
  const { short, hex } = toolLight(tool.id);
  const about = writeUps(tool.id);
  const agent = manifestAgents.find(({ moduleId }) => moduleId === AGENTS[tool.id]?.moduleId);
  const others = partners(tool, about);
  const lesson = getLessonBySlug(LESSON_SLUGS[tool.id] ?? tool.id);
  const stars = about[0]?.stars;
  const rgb = [1, 3, 5].map((at) => Number.parseInt(hex.slice(at, at + 2), 16)).join(", ");

  return (
    <div className={home.page} style={primaryColour(rgb)}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <section className={styles.hero}>
          <div aria-hidden="true" className={styles.air} />
          <div className={cn(home.gutter, styles.heroGrid)}>
            <Slab rgb={rgb} className={styles.name}>
              {short}
            </Slab>
            <div className={styles.copy}>
              <h1 className={styles.title}>{tool.title}</h1>
              <p className={home.lede}>
                <Rich>{(about[0] && sentences.get(about[0].id)) ?? tool.tagline}</Rich>
              </p>
              {tool.quickCommand && <CodeBlock code={tool.quickCommand} filename="Quick start" className={styles.command} />}
              <div className={styles.actions}>
                <a href={tool.docsUrl} target="_blank" rel="noopener noreferrer" className={home.cta}>
                  <span>
                    {tool.docsLabel === "GitHub" ? "See it on GitHub" : `Open ${tool.docsLabel}`}
                    <ArrowUpRight className="size-5" aria-hidden="true" />
                  </span>
                </a>
                {lesson && (
                  <Link href={`/learn/${lesson.slug}`} className={home.link}>
                    Take lesson {lesson.id + 1}
                  </Link>
                )}
                {stars !== undefined && stars > 0 && (
                  <span className={styles.stars}>
                    <Star aria-hidden="true" />
                    {stars.toLocaleString("en")}
                    <span className="sr-only"> stars on GitHub</span>
                  </span>
                )}
              </div>
            </div>
          </div>
        </section>

        <section className={home.section} aria-labelledby="about">
          <h2 id="about" className={`${home.title} max-w-[60rem]`}>
            What it <span className={home.spectrum}>does for you.</span>
          </h2>
          {agent && <AboutAgent agent={agent} command={tool.quickCommand} />}
          {about.map((entry) => (
            <About key={entry.id} entry={entry} named={about.length > 1} />
          ))}
        </section>

        {tool.id === "dcg" && <RemoveDcg />}

        {others.length > 0 && (
          <section className={home.section} aria-labelledby="partners">
            <h2 id="partners" className={`${home.title} max-w-[60rem]`}>
              Better <span className={home.spectrum}>with company.</span>
            </h2>
            <ul className={styles.partners}>
              {others.map((other) => (
                <li key={other.href} style={{ "--l": other.hex } as CSSProperties}>
                  <Link href={other.href} prefetch={false}>
                    <strong>{other.name}</strong>
                    <span>
                      <Rich>{other.text}</Rich>
                    </span>
                    <ArrowRight aria-hidden="true" />
                  </Link>
                </li>
              ))}
            </ul>
          </section>
        )}

        <section className={story.finale} aria-labelledby="more">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="more" className={`${home.title} max-w-[52rem]`}>
            That&apos;s one tool. <span className={home.spectrum}>Meet the rest.</span>
          </h2>
          <div className="mt-10 grid justify-items-center gap-7">
            <Link href="/tldr" className={home.cta}>
              <span>
                Every tool, in a sentence
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
            <Link href="/learn/commands" className={home.link}>
              Open the Command Reference
            </Link>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
