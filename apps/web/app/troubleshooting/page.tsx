import { ArrowUpRight } from "lucide-react";
import type { Metadata } from "next";
import Link from "next/link";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { Troubleshooting } from "./troubleshooting";

export const metadata: Metadata = {
  title: "Troubleshooting",
  description:
    "Paste an error from SSH, the installer or a coding agent, and see what's wrong and the command that fixes it.",
  alternates: { canonical: "/troubleshooting" },
};

export default function TroubleshootingPage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <Troubleshooting>
          <h1>
            <span>Find where</span> <Spectrum>it stops.</Spectrum>
          </h1>
          <p className={home.lede}>
            Your laptop reaches a server, the server runs my installer, and the installer sets up
            your agents. When something goes wrong, it&apos;s at one of those steps. Paste the error
            in below and I&apos;ll show you which one, and how to fix it.
          </p>
        </Troubleshooting>

        <section className={story.finale} aria-labelledby="stuck">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="stuck" className={`${home.title} max-w-[52rem]`}>
            Not in the list? <Spectrum>Tell me.</Spectrum>
          </h2>
          <p className={home.lede}>
            Open an issue with the whole error and what you were doing when it appeared. If it&apos;s
            my installer&apos;s fault, I&apos;ll fix it for everyone.
          </p>
          <div className="mt-10 grid justify-items-center gap-7">
            <a
              href="https://github.com/Dicklesworthstone/agentic_coding_flywheel_setup/issues"
              target="_blank"
              rel="noopener noreferrer"
              className={home.cta}
            >
              <span>
                Open an issue
                <ArrowUpRight className="size-5" aria-hidden="true" />
              </span>
            </a>
            <Link href="/glossary" className={home.link}>
              Or look up a word you don&apos;t know
            </Link>
          </div>
        </section>
      </main>
      <Footer />
    </div>
  );
}
