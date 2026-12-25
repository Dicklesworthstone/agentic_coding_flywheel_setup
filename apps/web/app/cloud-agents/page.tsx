import { ArrowRight } from "lucide-react";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { PageLink as Link } from "@/components/page-link";
import { Setup } from "./setup";

export default function CloudAgentsPage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <Setup />
        <section className={story.finale} aria-labelledby="whole-stack">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="whole-stack" className={`${home.title} max-w-[56rem]`}>
            Want <Spectrum>the whole thing?</Spectrum>
          </h2>
          <p className={home.lede}>
            This script has the tools an agent calls for itself. A server of your own gets the rest: the
            shell, tmux, every agent&apos;s CLI, and the services that keep running between sessions.
          </p>
          <div className="mt-10">
            <Link href="/wizard/os-selection" className={home.cta}>
              <span>
                Start the Wizard
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
