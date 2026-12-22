"use client";

import { ArrowUpRight, ChevronRight } from "lucide-react";
import Link from "next/link";
import type { ReactNode } from "react";
import { CopyLine } from "@/components/site/copy-line";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { Button } from "@/components/ui/button";
import { CodeBlock } from "@/components/ui/code-block";
import type { ToolCard } from "./tool-data";
import { TOOLS } from "./tool-data";

const DCG_REMOVAL = `# Remove hook only
dcg uninstall

# Remove the hook and dcg's config directory (binary stays)
dcg uninstall --purge

# Verify removal
dcg doctor

# Full removal: run uninstall.sh from a local dcg checkout you trust
bash ./uninstall.sh`;

function PageSection({
  id,
  title,
  children,
}: {
  id: string;
  title: string;
  children: ReactNode;
}) {
  return (
    <section
      aria-labelledby={id}
      className="grid gap-x-12 gap-y-5 border-t border-border py-10 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]"
    >
      <h2 id={id} className="font-mono text-2xl font-bold leading-tight tracking-[-0.04em]">
        {title}
      </h2>
      <div className="min-w-0">{children}</div>
    </section>
  );
}

interface ToolPageContentProps {
  tool: ToolCard;
}

export function ToolPageContent({ tool: doc }: ToolPageContentProps) {
  const relatedTools = doc.relatedTools
    .slice(0, 4)
    .map((toolId) => TOOLS[toolId])
    .filter(Boolean);

  return (
    <>
      <SiteHeader themeable />

      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 pb-10 sm:px-8 sm:pb-16">
          <PageIntro title={doc.title}>
            <p>{doc.tagline}</p>
            {/* May wrap: the longest docs label does not fit a small phone */}
            <Button
              asChild
              variant="outline"
              size="lg"
              className="mt-6 h-auto min-h-12 whitespace-normal py-2.5 text-foreground max-sm:w-full"
            >
              <a href={doc.docsUrl} target="_blank" rel="noopener noreferrer">
                View Full Documentation on {doc.docsLabel}
                <ArrowUpRight className="size-4" aria-hidden="true" />
              </a>
            </Button>
          </PageIntro>

          {doc.quickCommand && (
            <PageSection id="quick-start" title="Quick Start">
              <CopyLine command={doc.quickCommand} label="Quick start command" />
            </PageSection>
          )}

          {doc.id === "dcg" && (
            <PageSection id="uninstallation" title="Uninstallation">
              <p className="max-w-prose leading-relaxed text-secondary-foreground">
                Remove the hook only, remove the hook plus its config, or fully remove DCG with its
                uninstall script. While the binary is still installed, you can re-enable the hook
                anytime with{" "}
                <code className="font-mono text-[0.88em] text-foreground">dcg install</code>.
              </p>
              <CodeBlock code={DCG_REMOVAL} language="bash" className="mt-5" />
            </PageSection>
          )}

          {relatedTools.length > 0 && (
            <PageSection id="related-tools" title="Related Tools">
              <ul className="divide-y divide-border border-y border-border">
                {relatedTools.map((tool) => (
                  <li key={tool.id}>
                    <Link
                      href={`/learn/tools/${tool.id}`}
                      className="-mx-2 grid min-h-11 grid-cols-[minmax(0,1fr)_1rem] items-center gap-x-4 rounded-md px-2 py-3 transition-colors hover:bg-muted focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring"
                    >
                      <span className="sm:grid sm:grid-cols-[14rem_minmax(0,1fr)] sm:items-baseline sm:gap-x-6">
                        <span className="block font-semibold leading-6">{tool.title}</span>
                        <span className="block text-sm leading-6 text-muted-foreground">
                          {tool.tagline}
                        </span>
                      </span>
                      <ChevronRight className="size-4 text-muted-foreground" aria-hidden="true" />
                    </Link>
                  </li>
                ))}
              </ul>
            </PageSection>
          )}

          <p className="border-t border-border pt-4">
            <Link
              href="/learn/commands"
              className="inline-flex min-h-11 items-center font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
            >
              See all commands in the Command Reference
            </Link>
          </p>
        </div>
      </main>

      <SiteFooter />
    </>
  );
}
