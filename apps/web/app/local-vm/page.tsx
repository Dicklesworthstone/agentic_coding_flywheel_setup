import { ArrowRight } from "lucide-react";
import type { Metadata } from "next";
import { Footer } from "@/components/home/footer";
import home from "@/components/home/home.module.css";
import { HomeHeader } from "@/components/home/home-header";
import { Spectrum } from "@/components/home/spectrum";
import story from "@/components/home/story.module.css";
import { PageLink as Link } from "@/components/page-link";
import { Setup } from "./setup";

export const metadata: Metadata = {
  title: "Run It in a Local VM",
  description:
    "Try the whole setup without renting a server. Make a fresh Ubuntu virtual machine on your own computer, and install the coding agents and tools in there.",
  alternates: { canonical: "/local-vm" },
};

export default function LocalVmPage() {
  return (
    <div className={home.page}>
      <HomeHeader />
      <main id="main-content" tabIndex={-1}>
        <Setup>
          <h1>
            <span>A whole server,</span> <Spectrum>inside your computer.</Spectrum>
          </h1>
          <p className={home.lede}>
            You don&apos;t have to rent anything to try this. Make a fresh Ubuntu virtual machine and my
            installer sets up everything in there, away from your own files. When you&apos;re done with
            it, delete it.
          </p>
          <p className="mt-6">
            <Link href="/wizard/os-selection" className={`${home.link} inline-flex min-h-11 items-center`}>
              Or rent a server instead
            </Link>
          </p>
        </Setup>

        <section className={story.finale} aria-labelledby="rent">
          <div aria-hidden="true" className={story.horizon}>
            <i />
          </div>
          <h2 id="rent" className={`${home.title} max-w-[56rem]`}>
            Your laptop sleeps. <Spectrum>A server doesn&apos;t.</Spectrum>
          </h2>
          <p className={home.lede}>
            When you want agents working through the night, the wizard gets you a rented one with the
            same tools on it.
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
