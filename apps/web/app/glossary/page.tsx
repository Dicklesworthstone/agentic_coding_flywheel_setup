import { ArrowRight } from "lucide-react";
import type { Metadata } from "next";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { PageLink as Link } from "@/components/page-link";
import { jargonDictionary } from "@/lib/jargon";
import { Glossary } from "./glossary";

export const metadata: Metadata = {
  title: "Glossary",
  description:
    "Plain-English meanings for the words you'll meet while you set up a server and learn to work with coding agents.",
  alternates: { canonical: "/glossary" },
};

export default function GlossaryPage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <Glossary>
          <h1>
            <span>Jargon,</span> <Spectrum>translated.</Spectrum>
          </h1>
          <p className={home.lede}>
            {Object.keys(jargonDictionary).length} words you&apos;ll run into here, explained the way
            I&apos;d explain them to a friend. When a word has a dotted underline anywhere on this
            site, it leads here.
          </p>
        </Glossary>

        <section className={story.finale} aria-labelledby="next">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="next" className={`${home.title} max-w-[52rem]`}>
            You don&apos;t have to know them all. <Spectrum>Just start.</Spectrum>
          </h2>
          <div className="mt-10 grid justify-items-center gap-7">
            <Link href="/wizard/os-selection" className={home.cta}>
              <span>
                Start the Wizard
                <ArrowRight className="size-5" aria-hidden="true" />
              </span>
            </Link>
            <Link href="/learn" className={home.link}>
              Or take the lessons
            </Link>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
