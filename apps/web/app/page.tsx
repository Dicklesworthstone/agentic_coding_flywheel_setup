import { ArrowRight } from "lucide-react";
import { Footer } from "@/components/home/footer";
import { Hero } from "@/components/home/hero";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { InstallCommand } from "@/components/home/install-command";
import { Journey } from "@/components/home/journey";
import { Spectrum } from "@/components/home/spectrum";
import { About, AlwaysOn, Cost, Fit, Guides, Marquee } from "@/components/home/story";
import story from "@/components/home/story.module.css";
import { SwarmSession } from "@/components/home/swarm-session";
import { ToolStage } from "@/components/home/tool-stage";
import { PageLink as Link } from "@/components/page-link";
import { manifestTools } from "@/lib/generated/manifest-tools";

// The tool pages' list, rounded down to the nearest 5. A few of those tools are
// opt-in, but a default install also brings languages, agents and shell tools
// that have no page of their own, so this still understates it.
const TOOL_COUNT_LABEL = `${Math.floor(manifestTools.length / 5) * 5}+`;

export default function HomePage() {
  return (
    <div className={`dark ${home.page}`}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <Hero toolCount={TOOL_COUNT_LABEL} />

        <section className={home.section} aria-labelledby="crew-title">
          <h2 id="crew-title" className={`${home.title} mx-auto max-w-[56rem] text-center`}>
            You write the plan. <Spectrum>They build it.</Spectrum>
          </h2>
          <div className="mt-12 sm:mt-16">
            <SwarmSession />
          </div>
        </section>

        <section className={home.section} aria-labelledby="tools-title">
          <h2 id="tools-title" className={`${home.title} max-w-[60rem]`}>
            Ten tools keep the <Spectrum>wheel turning.</Spectrum>
          </h2>
          <p className={home.lede}>
            I originally built these for my own work. They feed each other, so every project you
            finish makes the next one faster.{" "}
            <Link href="/flywheel" className={home.link}>
              See how they connect
            </Link>
          </p>
          <div className="mt-12 sm:mt-16">
            <ToolStage />
          </div>
        </section>

        <section className="relative py-16 sm:py-24" aria-labelledby="install-title">
          <div className={`${home.gutter} mx-auto max-w-[88rem]`}>
            <h2 id="install-title" className={`${home.title} mx-auto max-w-[60rem] text-center`}>
              One command installs <Spectrum>all of it.</Spectrum>
            </h2>
            <p className={`${home.lede} mx-auto text-center`}>
              Every upstream installer is checked against a known SHA256 before it runs. If your
              connection drops halfway, run the command again and it picks up where it stopped.
            </p>
          </div>
          <div className="mt-10 sm:mt-14">
            <Marquee />
          </div>
        </section>

        <section className={home.section} aria-labelledby="steps-title">
          <div className="grid gap-12 lg:grid-cols-2 lg:gap-20">
            <div className="lg:sticky lg:top-32 lg:self-start">
              <h2 id="steps-title" className={home.title}>
                Never opened a terminal? <Spectrum>Good.</Spectrum>
              </h2>
              <p className={home.lede}>
                The wizard starts at “I have a laptop” and gives you one thing to do at a time. Every
                command is ready to copy, and it tells you what you should see next.
              </p>
              <div className="mt-8 grid gap-3">
                <Link href="/omarchy" className={home.aside}>
                  <span>
                    <b>On Omarchy or Arch?</b> The same command works, and it keeps your prompt.
                  </span>
                  <ArrowRight className="size-5 shrink-0" aria-hidden="true" />
                </Link>
                <Link href="/cloud-agents" className={home.aside}>
                  <span>
                    <b>Working with a cloud agent?</b> A small setup script puts br, bv, Agent Mail,
                    ubs and cass into every session.
                  </span>
                  <ArrowRight className="size-5 shrink-0" aria-hidden="true" />
                </Link>
              </div>
            </div>
            <Journey />
          </div>
        </section>

        <section id="guides" className={`${home.section} scroll-mt-10`} aria-labelledby="guides-title">
          <h2 id="guides-title" className={`${home.title} max-w-[58rem]`}>
            Then learn <Spectrum>how I use it.</Spectrum>
          </h2>
          <p className={home.lede}>
            Two free guides cover the whole way I work, with the exact prompts to paste.
          </p>
          <div className="mt-12 sm:mt-16">
            <Guides />
          </div>
        </section>

        <section className={home.section} aria-labelledby="server-title">
          <h2 id="server-title" className={`${home.title} max-w-[62rem]`}>
            Your laptop sleeps. <Spectrum>Your server doesn&apos;t.</Spectrum>
          </h2>
          <div className="mt-12 sm:mt-16">
            <AlwaysOn />
          </div>
        </section>

        <section id="pricing" className={`${home.section} scroll-mt-20`} aria-labelledby="cost-title">
          <h2 id="cost-title" className={home.title}>
            What it really costs
          </h2>
          <div className="mt-8 sm:mt-10">
            <Cost />
          </div>
        </section>

        <section id="is-this-for-you" className={`${home.section} scroll-mt-20`} aria-labelledby="fit-title">
          <h2 id="fit-title" className={home.title}>
            Is this for you?
          </h2>
          <div className="mt-10 sm:mt-14">
            <Fit />
          </div>
        </section>

        <section className={home.section} aria-labelledby="about-title">
          <About />
        </section>

        <section className={story.finale} aria-labelledby="finale-title">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="finale-title" className={`${home.title} max-w-[52rem]`}>
            Give it a push. <Spectrum>It keeps going.</Spectrum>
          </h2>
          <div className="mt-10 grid w-full max-w-[37.5rem] justify-items-center gap-4">
            <Link href="/wizard/os-selection" className={home.cta}>
              <span>
                Set up your flywheel
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
            <InstallCommand label="Install command, once more" />
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
