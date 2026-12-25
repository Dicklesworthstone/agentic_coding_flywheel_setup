import { ArrowRight } from "lucide-react";
import { toolPagePath } from "@/app/learn/tools/[tool]/tool-data";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { InstallCommand } from "@/components/home/install-command";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { PageLink as Link } from "@/components/page-link";
import styles from "@/components/tldr/tldr.module.css";
import { TldrDrum } from "@/components/tldr/tldr-hero";
import { type CatalogJob, TldrToolGrid } from "@/components/tldr/tldr-tool-grid";
import { getToolHex } from "@/lib/manifest-adapter";
import { tldrFlywheelTools, tldrJobs, tldrTotalStars } from "@/lib/tldr-content";

/* ----------------------------------------------------------------------- Data */

const toolById = new Map(tldrFlywheelTools.map((tool) => [tool.id, tool]));

const JOBS: CatalogJob[] = tldrJobs.map((job) => ({
  ...job,
  tools: job.tools.map((tool) => ({
    id: tool.id,
    short: tool.shortName,
    name: tool.name,
    hex: getToolHex(tool.id, tool.shortName),
    sentence: tool.sentence,
    what: tool.whatItDoes,
    why: tool.whyItsUseful,
    features: tool.keyFeatures,
    builtWith: tool.techStack,
    worksWith: tool.synergies.flatMap(({ toolId, description }) => {
      const other = toolById.get(toolId);
      return other ? [{ id: toolId, short: other.shortName, hex: getToolHex(toolId, other.shortName), text: description }] : [];
    }),
    cli: tool.cliName ?? null,
    command: tool.commandExample ?? null,
    repo: tool.href,
    stars: tool.stars ?? 0,
    page: toolPagePath(tool.id),
  })),
}));

/** Where a colour sits in the site's own order: cyan, blue, violet, magenta, amber, then green back to cyan. */
function hue(hex: string): number {
  const [r, g, b] = [1, 3, 5].map((at) => Number.parseInt(hex.slice(at, at + 2), 16));
  const max = Math.max(r, g, b);
  const range = max - Math.min(r, g, b) || 1;
  const sector = max === r ? ((g - b) / range + 6) % 6 : max === g ? (b - r) / range + 2 : (r - g) / range + 4;
  return (sector * 60 + 360 - 175) % 360;
}

/** Round the rim by colour, so the lit wheel runs through the whole spectrum. */
const RIM = JOBS.flatMap((job) => job.tools)
  .map(({ id, short, name, hex }) => ({ id, short, name, hex }))
  .sort((a, b) => hue(a.hex) - hue(b.hex));

/* ----------------------------------------------------------------------- Page */

export default function TldrPage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <section className={styles.hero}>
          <div className={`${home.gutter} ${styles.heroGrid}`}>
            <div className={styles.copy}>
              <h1 className={styles.heading}>
                <span>Every tool,</span> <Spectrum>in a sentence.</Spectrum>
              </h1>
              <p className={home.lede}>
                These are the programs I wrote so I could work with a lot of coding agents at once.
                Find the one you need, then open it for the details and a command to try.
              </p>
              <p className={styles.numbers}>
                <span>
                  <b>{RIM.length}</b> tools
                </span>
                <span>
                  <b>{tldrTotalStars.toLocaleString("en")}+</b> GitHub stars
                </span>
                <span>
                  <b>$0</b> to use
                </span>
              </p>
            </div>
            <div className={styles.stage}>
              <TldrDrum tools={RIM} />
            </div>
          </div>
        </section>

        <TldrToolGrid jobs={JOBS} first="ntm" />

        <section className={home.section} aria-labelledby="why-title">
          <h2 id="why-title" className={`${home.title} max-w-[60rem]`}>
            Why I call it <Spectrum>a flywheel.</Spectrum>
          </h2>
          <p className={home.lede}>
            A flywheel is slow to start, and then every push adds to the ones before it. These tools
            work the same way, because each one leaves something behind that another can use.
          </p>
          <ul className={`${story.facts} text-slate-300`}>
            <li>
              <b>Work leaves a trail</b>
              Every session ends up in a history that CASS can search. CM reads it and writes down
              what worked.
            </li>
            <li>
              <b>The next job starts ahead</b>
              Agents begin with those rules, BV points them at the task that frees up the most
              others, and Mail keeps them off each other&apos;s files.
            </li>
            <li>
              <b>And I keep speeding up</b>
              With the rest of the tools behind me, I shipped the 20,000 lines of Go that became BV
              in a single day.
            </li>
          </ul>
          <p className="mt-10 sm:mt-14">
            <Link href="/flywheel" className={home.link}>
              Spin the wheel to see how they connect
            </Link>
          </p>
        </section>

        <section className={story.finale} aria-labelledby="get-started">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="get-started" className={`${home.title} max-w-[52rem]`}>
            One command <Spectrum>gets you going.</Spectrum>
          </h2>
          <div className="mt-10 grid w-full max-w-[37.5rem] justify-items-center gap-4">
            <Link href="/wizard/os-selection" className={home.cta}>
              <span>
                Start the Wizard
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
            <InstallCommand />
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
