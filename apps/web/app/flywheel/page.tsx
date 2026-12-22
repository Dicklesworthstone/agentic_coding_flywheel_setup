"use client";

import { Check, ChevronDown, Copy, ExternalLink } from "lucide-react";
import Link from "next/link";
import { type ReactNode, useEffect, useId, useRef, useState } from "react";
import FlywheelVisualization, { WithFlags } from "@/components/flywheel-visualization";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { Button } from "@/components/ui/button";
import {
  type AgentPrompt,
  agentPrompts,
  type FlywheelTool,
  flywheelDescription,
  flywheelToolCount,
  flywheelTools,
  synergyExplanations,
  type WorkflowScenario,
  workflowScenarios,
} from "@/lib/flywheel";
import { REPO_URL } from "@/lib/site-nav";
import { cn, copyTextToClipboard } from "@/lib/utils";

const inlineLink =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

const insetFocus =
  "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring";

const shortNames = new Map(flywheelTools.map((tool) => [tool.id, tool.shortName]));
const shortName = (id: string) => shortNames.get(id) ?? id;

// ============================================================
// SHARED PIECES
// ============================================================

/** One section: the heading and its explanation in a narrow column, the content beside it. */
function Section({
  id,
  title,
  intro,
  children,
}: {
  id: string;
  title: string;
  intro?: ReactNode;
  children: ReactNode;
}) {
  return (
    <section aria-labelledby={id} className="border-t border-border">
      <div className="mx-auto grid max-w-6xl gap-x-12 gap-y-8 px-5 py-12 sm:px-8 sm:py-20 lg:grid-cols-[minmax(0,1fr)_minmax(0,2.2fr)]">
        <div>
          <h2
            id={id}
            className="font-mono text-2xl font-bold leading-[1.15] tracking-[-0.04em] sm:text-3xl"
          >
            {title}
          </h2>
          {intro && <p className="mt-4 max-w-xl leading-relaxed text-muted-foreground">{intro}</p>}
        </div>
        <div className="min-w-0">{children}</div>
      </div>
    </section>
  );
}

/** The step text marks commands with backticks; set those in mono. */
function WithCode({ text }: { text: string }) {
  return text.split("`").map((part, i) =>
    i % 2 === 1 ? (
      <code key={i} className="rounded-sm bg-muted px-1 py-0.5 font-mono text-[0.875em]">
        <WithFlags text={part} />
      </code>
    ) : (
      part
    ),
  );
}

function CopyButton({ text, label }: { text: string; label: string }) {
  const [copied, setCopied] = useState(false);
  const resetTimer = useRef<ReturnType<typeof setTimeout> | null>(null);

  useEffect(
    () => () => {
      if (resetTimer.current) clearTimeout(resetTimer.current);
    },
    [],
  );

  const copy = async () => {
    if (!(await copyTextToClipboard(text))) return;
    setCopied(true);
    if (resetTimer.current) clearTimeout(resetTimer.current);
    resetTimer.current = setTimeout(() => {
      setCopied(false);
      resetTimer.current = null;
    }, 2000);
  };

  return (
    <>
      <button
        type="button"
        onClick={copy}
        aria-label={copied ? "Copied" : label}
        title={label}
        className={cn(
          "inline-flex size-11 shrink-0 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground",
          insetFocus,
        )}
      >
        {copied ? (
          <Check className="size-4 text-green" aria-hidden="true" />
        ) : (
          <Copy className="size-4" aria-hidden="true" />
        )}
      </button>
      <span role="status" className="sr-only">
        {copied ? "Copied" : ""}
      </span>
    </>
  );
}

// ============================================================
// WORKFLOWS
// ============================================================

function WorkflowRow({
  scenario,
  defaultOpen = false,
}: {
  scenario: WorkflowScenario;
  defaultOpen?: boolean;
}) {
  const [open, setOpen] = useState(defaultOpen);
  const panelId = useId();
  const tools = [...new Set(scenario.steps.map((step) => shortName(step.tool)))];

  return (
    <li>
      <h3>
        <button
          type="button"
          onClick={() => setOpen(!open)}
          aria-expanded={open}
          aria-controls={panelId}
          className={cn(
            "group flex w-full items-center gap-4 rounded-sm py-4 text-left sm:py-5",
            insetFocus,
          )}
        >
          <span className="grid min-w-0 flex-1 gap-x-6 gap-y-1 md:grid-cols-[minmax(0,1fr)_minmax(0,14rem)] md:items-baseline">
            <span className="font-semibold transition-colors group-hover:text-primary">
              {scenario.title}
            </span>
            <span className="font-mono text-sm text-muted-foreground">{tools.join("  ")}</span>
          </span>
          <ChevronDown
            aria-hidden="true"
            className={cn(
              "size-4 shrink-0 text-muted-foreground transition-transform",
              open && "rotate-180",
            )}
          />
        </button>
      </h3>
      <div id={panelId} hidden={!open} className="pb-7">
        <p className="max-w-2xl leading-relaxed text-muted-foreground">{scenario.description}</p>
        <ol className="mt-5 space-y-5">
          {scenario.steps.map((step, i) => (
            <li
              key={step.action}
              className="grid grid-cols-[1.5rem_minmax(0,1fr)] gap-y-1 sm:grid-cols-[1.75rem_4.5rem_minmax(0,1fr)]"
            >
              <span aria-hidden="true" className="font-mono text-sm leading-6 text-muted-foreground">
                {i + 1}
              </span>
              <span className="font-mono text-sm font-bold leading-6 text-primary">
                {shortName(step.tool)}
              </span>
              <span className="min-w-0 max-sm:col-start-2">
                <span className="block leading-6">
                  <WithCode text={step.action} />
                </span>
                <span className="mt-0.5 block text-sm leading-relaxed text-muted-foreground">
                  {step.result}
                </span>
              </span>
            </li>
          ))}
        </ol>
        <p className="mt-5 text-sm text-muted-foreground">Time: {scenario.timeframe}</p>
      </div>
    </li>
  );
}

function WorkflowSection() {
  return (
    <Section
      id="workflows-heading"
      title="A few working days"
      intro="Daily routines from real projects, step by step, with the tool that does each part."
    >
      <ul className="divide-y divide-border border-y border-border">
        {workflowScenarios.map((scenario, i) => (
          <WorkflowRow key={scenario.id} scenario={scenario} defaultOpen={i === 0} />
        ))}
      </ul>
    </Section>
  );
}

// ============================================================
// PROMPTS
// ============================================================

function PromptRow({ prompt }: { prompt: AgentPrompt }) {
  const [open, setOpen] = useState(false);
  const panelId = useId();

  return (
    <li>
      <div className="flex items-start gap-1">
        <h3 className="min-w-0 flex-1">
          <button
            type="button"
            onClick={() => setOpen(!open)}
            aria-expanded={open}
            aria-controls={panelId}
            className={cn("group flex w-full items-start gap-3 rounded-sm py-4 text-left", insetFocus)}
          >
            <ChevronDown
              aria-hidden="true"
              className={cn(
                "mt-1 size-4 shrink-0 text-muted-foreground transition-transform",
                !open && "-rotate-90",
              )}
            />
            <span className="min-w-0">
              <span className="block font-semibold transition-colors group-hover:text-primary">
                {prompt.title}
              </span>
              <span className="mt-0.5 block text-sm font-normal leading-relaxed text-muted-foreground">
                {prompt.whenToUse}
              </span>
            </span>
          </button>
        </h3>
        <span className="pt-2.5">
          <CopyButton text={prompt.prompt} label={`Copy prompt: ${prompt.title}`} />
        </span>
      </div>
      <div id={panelId} hidden={!open} className="pb-6 pl-7">
        <p className="max-w-2xl whitespace-pre-wrap border-l-2 border-border pl-4 font-mono text-[0.8125rem] leading-relaxed">
          {prompt.prompt}
        </p>
        <p className="mt-4 text-sm text-muted-foreground">
          Best with{" "}
          <span className="font-mono text-foreground">
            {prompt.bestWith.map(shortName).join(", ")}
          </span>
        </p>
      </div>
    </li>
  );
}

function PromptsSection() {
  return (
    <Section
      id="prompts-heading"
      title="The prompts behind them"
      intro={
        <>
          Open one to read it, or copy it straight into a session. The{" "}
          <Link href="/workflow" className={inlineLink}>
            agentic workflow
          </Link>{" "}
          page shows where each belongs, and has the rest of the library.
        </>
      }
    >
      <ul className="divide-y divide-border border-y border-border">
        {agentPrompts.map((prompt) => (
          <PromptRow key={prompt.id} prompt={prompt} />
        ))}
      </ul>
    </Section>
  );
}

// ============================================================
// SYNERGIES
// ============================================================

function SynergySection() {
  return (
    <Section
      id="combinations-heading"
      title="Combinations worth knowing"
      intro="Pairs and trios that do more together than apart."
    >
      <dl className="divide-y divide-border border-y border-border">
        {synergyExplanations.map((synergy) => (
          <div
            key={synergy.title}
            className="grid gap-x-8 gap-y-1.5 py-4 sm:py-5 md:grid-cols-[minmax(0,13rem)_minmax(0,1fr)]"
          >
            <dt className="flex flex-wrap items-baseline justify-between gap-x-4 gap-y-1 md:block">
              <span className="font-semibold leading-snug">{synergy.title}</span>
              <span className="font-mono text-sm text-primary md:mt-1 md:block">
                {synergy.tools.map(shortName).join(" + ")}
              </span>
            </dt>
            <dd className="text-[0.9375rem] leading-relaxed text-muted-foreground max-sm:text-sm">
              {synergy.description}
            </dd>
          </div>
        ))}
      </dl>
    </Section>
  );
}

// ============================================================
// TOOL INDEX
// ============================================================

/** Rows a phone shows before asking; the map above already reaches every tool. */
const PHONE_ROWS = 10;

function ToolRow({ tool, hiddenOnPhone }: { tool: FlywheelTool; hiddenOnPhone: boolean }) {
  return (
    <tr className={cn("align-baseline", hiddenOnPhone && "max-md:hidden")}>
      <td className="w-20 py-1 pr-3 font-mono text-sm font-bold">{tool.shortName}</td>
      <th scope="row" className="py-1 pr-6 text-left font-normal">
        <a
          href={tool.href}
          target="_blank"
          rel="noopener noreferrer"
          className="group inline-flex min-h-11 items-center gap-2 rounded-sm font-medium leading-snug underline-offset-4 hover:text-primary hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
        >
          {tool.name}
          <ExternalLink
            aria-hidden="true"
            className="size-3.5 shrink-0 text-muted-foreground group-hover:text-primary"
          />
        </a>
      </th>
      <td className="py-3 pr-6 text-sm leading-snug text-muted-foreground max-md:hidden">
        {tool.tagline}
      </td>
      <td className="py-3 pr-4 text-sm text-muted-foreground max-xl:hidden">{tool.language}</td>
      <td className="py-3 text-right font-mono text-sm tabular-nums text-muted-foreground max-md:hidden">
        {tool.stars?.toLocaleString("en-US")}
      </td>
      <td className="w-14 py-1 pl-2 text-right align-middle max-md:hidden">
        {tool.installCommand && (
          <CopyButton text={tool.installCommand} label={`Copy install command for ${tool.name}`} />
        )}
      </td>
    </tr>
  );
}

function ToolsSection() {
  const [showAll, setShowAll] = useState(false);

  return (
    <section aria-labelledby="tools-heading" className="border-t border-border">
      <div className="mx-auto max-w-6xl px-5 py-12 sm:px-8 sm:py-20">
        <h2
          id="tools-heading"
          className="font-mono text-2xl font-bold leading-[1.15] tracking-[-0.04em] sm:text-3xl"
        >
          All {flywheelToolCount} tools
        </h2>
        <p className="mt-4 max-w-2xl leading-relaxed text-muted-foreground">
          Each tool does one job, and they pass work along through JSON, MCP and Git. They are
          written in {new Intl.ListFormat("en-GB").format(flywheelDescription.metrics.languages)},
          and came out of daily use with several agents on production codebases. The{" "}
          <Link href="/tldr" className={inlineLink}>
            tool catalog
          </Link>{" "}
          describes each one in more depth.
        </p>

        <table className="mt-8 w-full border-collapse text-left">
          <caption className="sr-only">
            Every tool, linked to its source, with a button that copies its install command
          </caption>
          <thead className="max-md:sr-only">
            <tr className="border-b border-border font-mono text-sm">
              <th scope="col" className="pb-3 pr-3 font-bold">
                Tool
              </th>
              <th scope="col" className="pb-3 pr-6 font-bold">
                Name
              </th>
              <th scope="col" className="pb-3 pr-6 font-bold max-md:hidden">
                What it does
              </th>
              <th scope="col" className="pb-3 pr-4 font-bold max-xl:hidden">
                Written in
              </th>
              <th scope="col" className="pb-3 text-right font-bold max-md:hidden">
                Stars
              </th>
              <th scope="col" className="pb-3 pl-8 text-right font-bold max-md:hidden">
                Install
              </th>
            </tr>
          </thead>
          <tbody className="divide-y divide-border border-b border-border max-md:border-t">
            {flywheelTools.map((tool, i) => (
              <ToolRow key={tool.id} tool={tool} hiddenOnPhone={!showAll && i >= PHONE_ROWS} />
            ))}
          </tbody>
        </table>
        {!showAll && (
          <button
            type="button"
            onClick={() => setShowAll(true)}
            className="mt-2 min-h-11 rounded-sm font-medium text-primary underline-offset-4 hover:underline focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring md:hidden"
          >
            Show all {flywheelToolCount} tools
          </button>
        )}
      </div>
    </section>
  );
}

// ============================================================
// CLOSE
// ============================================================

function ClosingSection() {
  return (
    <section aria-labelledby="closing-heading" className="border-t border-border">
      <div className="mx-auto max-w-6xl px-5 py-12 sm:px-8 sm:py-20">
        <h2
          id="closing-heading"
          className="font-mono text-2xl font-bold leading-[1.15] tracking-[-0.04em] sm:text-3xl"
        >
          Set them up on a server
        </h2>
        <p className="mt-4 max-w-2xl text-lg leading-relaxed text-muted-foreground">
          You do not install these one by one. The wizard takes you from a blank server to a working
          setup in about 30 minutes.
        </p>
        <div className="mt-7 flex flex-wrap items-center gap-x-7 gap-y-3">
          <Button asChild size="lg" className="max-sm:w-full">
            <Link href="/wizard/os-selection">Start the wizard</Link>
          </Button>
          <a
            href={REPO_URL}
            target="_blank"
            rel="noopener noreferrer"
            className={cn(inlineLink, "inline-flex min-h-11 items-center")}
          >
            View source
          </a>
        </div>
      </div>
    </section>
  );
}

// ============================================================
// PAGE
// ============================================================

export default function FlywheelPage() {
  return (
    <div className="min-h-screen bg-background text-foreground">
      <SiteHeader themeable />
      <main id="main-content" tabIndex={-1}>
        <div className="mx-auto max-w-6xl px-5 pb-12 sm:px-8 sm:pb-20">
          <PageIntro title="How the tools feed each other" className="pb-7 sm:pb-8 sm:pt-12">
            Each of the {flywheelToolCount} tools works with at least one other. Pick one to see
            how.
          </PageIntro>
          <FlywheelVisualization />
        </div>
        <WorkflowSection />
        <PromptsSection />
        <SynergySection />
        <ToolsSection />
        <ClosingSection />
      </main>
      <SiteFooter />
    </div>
  );
}
