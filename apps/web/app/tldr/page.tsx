import Link from "next/link";
import { CopyLine } from "@/components/site/copy-line";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { catalogTools } from "@/components/tldr/catalog";
import { TldrHero } from "@/components/tldr/tldr-hero";
import { TldrSynergyDiagram } from "@/components/tldr/tldr-synergy-diagram";
import { TldrToolGrid } from "@/components/tldr/tldr-tool-grid";
import { ErrorBoundary } from "@/components/ui/error-boundary";

const INSTALL_COMMAND = `curl -fsSL https://raw.githubusercontent.com/Dicklesworthstone/agentic_coding_flywheel_setup/main/install.sh | bash -s -- --yes --mode vibe`;

const inlineLink =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

const sectionTitle = "font-mono text-3xl font-bold leading-[1.15] tracking-[-0.04em]";

export default function TldrPage() {
  return (
    <>
      <SiteHeader themeable sticky={false} />
      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 pb-16 sm:px-8 sm:pb-24">
          <TldrHero id="tldr-hero" tools={catalogTools} />
          <ErrorBoundary>
            <TldrToolGrid tools={catalogTools} />
          </ErrorBoundary>
        </div>

        <section aria-labelledby="synergy-heading" className="border-t border-border">
          <div className="mx-auto max-w-6xl px-5 py-14 sm:px-8 sm:py-20">
            <h2 id="synergy-heading" className={sectionTitle}>
              How the core tools connect
            </h2>
            <p className="mb-8 mt-4 max-w-2xl text-lg leading-relaxed text-muted-foreground">
              Every session becomes history you can search, and what worked becomes a rule the next
              agent can recall. Task dependencies show what to do next, and reserved files keep
              agents out of each other&apos;s way. Choose a tool to see each connection.
            </p>
            <ErrorBoundary>
              <TldrSynergyDiagram tools={catalogTools} showConnections />
            </ErrorBoundary>
          </div>
        </section>

        <section
          id="get-started"
          aria-labelledby="get-started-heading"
          className="scroll-mt-20 border-t border-border"
        >
          <div className="mx-auto max-w-6xl px-5 py-14 sm:px-8 sm:py-20">
            <h2 id="get-started-heading" className={sectionTitle}>
              Get started
            </h2>
            <p className="mt-4 max-w-2xl text-lg leading-relaxed text-muted-foreground">
              One command sets up a fresh server with the stack, in about 30 minutes. If you have
              not rented a server yet, the{" "}
              <Link href="/wizard/os-selection" className={inlineLink}>
                step-by-step wizard
              </Link>{" "}
              starts there.
            </p>
            <CopyLine command={INSTALL_COMMAND} label="Install command" className="mt-8" />
          </div>
        </section>
      </main>
      <SiteFooter />
    </>
  );
}
