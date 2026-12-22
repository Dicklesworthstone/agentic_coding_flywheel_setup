import { ArrowRight } from "lucide-react";
import Image from "next/image";
import Link from "next/link";
import type { ReactNode } from "react";
import { GuideCovers } from "@/components/complete-guide/guide-covers";
import { SessionScene } from "@/components/home/session-scene";
import { SetupSteps } from "@/components/home/setup-steps";
import { Jargon } from "@/components/jargon";
import { CopyLine } from "@/components/site/copy-line";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { Button } from "@/components/ui/button";
import { manifestTools } from "@/lib/generated/manifest-tools";
import { TOTAL_LESSONS } from "@/lib/lessons";
import { cn } from "@/lib/utils";
import { VPS_TOP_PICK } from "@/lib/vpsProviders";

// The "N+ tools" claim is derived from the generated manifest and rounded down
// to the nearest 5 so the copy can only understate.
const TOOL_COUNT_LABEL = `${Math.floor(manifestTools.length / 5) * 5}+`;
const VPS_PRICE = VPS_TOP_PICK.recommended.priceUSD;

const inlineLink =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

/** A section's opening: the claim in the foreground, the explanation beside it in grey. */
function SectionHeading({
  id,
  title,
  children,
  className,
}: {
  id?: string;
  title: string;
  children?: ReactNode;
  className?: string;
}) {
  return (
    <div className={cn("max-w-3xl", className)}>
      <h2 id={id} className="font-mono text-3xl font-bold leading-[1.15] tracking-[-0.04em]">
        {title}
      </h2>
      {children && (
        <p className="mt-4 max-w-2xl text-lg leading-relaxed text-muted-foreground">{children}</p>
      )}
    </div>
  );
}

function Section({
  id,
  labelledBy,
  children,
}: {
  id?: string;
  labelledBy: string;
  children: ReactNode;
}) {
  return (
    <section id={id} aria-labelledby={labelledBy} className="scroll-mt-16 border-t border-border">
      <div className="mx-auto max-w-6xl px-5 py-14 sm:px-8 sm:py-24">{children}</div>
    </section>
  );
}

const OTHER_WAYS_IN = [
  {
    href: "/omarchy",
    title: "On Omarchy or Arch",
    detail: "The same command detects your distro and leaves your prompt alone.",
  },
  {
    href: "/cloud-agents",
    title: "In a cloud agent",
    detail: "A setup script puts the core tools into every hosted session.",
  },
  {
    href: "/local-vm",
    title: "In a virtual machine",
    detail: "Try the whole thing on your own computer. Nothing to rent.",
  },
] as const;

function Hero() {
  return (
    <section aria-labelledby="hero-heading" className="bg-gradient-hero">
      <div className="mx-auto max-w-6xl px-5 pb-14 pt-10 sm:px-8 sm:pb-20 sm:pt-16">
        <h1
          id="hero-heading"
          className="font-mono text-5xl font-bold leading-[1.08] tracking-[-0.055em]"
        >
          AI agents coding for you,{" "}
          <span className="text-muted-foreground lg:block">on your own server.</span>
        </h1>
        <div className="mt-6 grid gap-x-12 gap-y-7 lg:grid-cols-[minmax(0,1fr)_auto] lg:items-center">
          <p className="max-w-2xl text-lg leading-relaxed text-muted-foreground">
            Agent Flywheel turns a blank <Jargon term="vps">Ubuntu server</Jargon> into a working home
            for <Jargon term="claude-code">Claude Code</Jargon>, <Jargon term="codex">Codex</Jargon>{" "}
            and <Jargon term="antigravity-cli">Antigravity</Jargon>, with {TOOL_COUNT_LABEL} developer
            tools already configured. It is free, and you do not need to have used a terminal before.
          </p>
          <div className="flex flex-col gap-3 sm:flex-row sm:items-center sm:gap-5 lg:flex-col lg:gap-3">
            <Button asChild size="lg" className="group lg:w-full lg:px-10">
              <Link href="/wizard/os-selection">
                Start the wizard
                <ArrowRight
                  aria-hidden="true"
                  className="size-4 transition-transform group-hover:translate-x-1"
                />
              </Link>
            </Button>
            <p className="text-sm text-muted-foreground max-sm:text-center">
              About 30 minutes, start to finish
            </p>
          </div>
        </div>

        <SessionScene className="mt-10 sm:mt-14" />

        <div className="mt-12 grid gap-x-12 gap-y-4 border-t border-border pt-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,1.55fr)] lg:items-center">
          <p className="leading-relaxed text-muted-foreground">
            <span className="font-medium text-foreground">Already have a fresh server?</span> Skip the
            wizard and run the installer.
          </p>
          <CopyLine
            command="curl -fsSL https://agent-flywheel.com/install | bash"
            label="Install command"
          />
        </div>
      </div>
    </section>
  );
}

const INCLUDED: readonly { title: string; body: ReactNode }[] = [
  {
    title: "Three coding agents",
    body: (
      <>
        <Jargon term="claude-code">Claude Code</Jargon>, <Jargon term="codex">Codex CLI</Jargon> and{" "}
        <Jargon term="antigravity-cli">Antigravity CLI</Jargon>, installed and set up for long
        coding sessions. Grok CLI, oh-my-pi and OpenCode are opt-in extras.
      </>
    ),
  },
  {
    title: "Tools that let them work together",
    body: (
      <>
        <Jargon term="ntm">NTM</Jargon> launches and watches many agents,{" "}
        <Jargon term="beads">Beads</Jargon> keeps one task list,{" "}
        <Jargon term="agent-mail">Agent Mail</Jargon> reserves files, and{" "}
        <Jargon term="ru">RU</Jargon> keeps your repos in sync.{" "}
        <Link href="/tldr" className={inlineLink}>
          Browse the catalog
        </Link>
      </>
    ),
  },
  {
    title: "A shell you will like using",
    body: (
      <>
        <Jargon term="zsh">zsh</Jargon> with <Jargon term="powerlevel10k">powerlevel10k</Jargon>,{" "}
        <Jargon term="atuin">atuin</Jargon>, <Jargon term="fzf">fzf</Jargon>,{" "}
        <Jargon term="zoxide">zoxide</Jargon> and <Jargon term="tmux">tmux</Jargon>, plus Bun, Python,
        Rust and Go.
      </>
    ),
  },
  {
    title: "An installer you can run twice",
    body: (
      <>
        If something fails halfway, run the same command and it picks up where it stopped.
        Downloaded installers are checked against known <Jargon term="sha256">SHA256</Jargon> sums.
        Afterwards, <code className="font-mono text-[0.9em]">acfs doctor</code> tests every tool.
      </>
    ),
  },
  {
    title: "Your choice of guard rails",
    body: (
      <>
        Vibe mode turns off permission prompts so agents never stop to ask. It is meant for a
        throwaway server. Safe mode keeps the prompts and the{" "}
        <Jargon term="sudo">sudo</Jargon> password.{" "}
        <Link href="/docs/security" className={inlineLink}>
          Protect your accounts
        </Link>
      </>
    ),
  },
  {
    title: "Lessons, on the server and here",
    body: (
      <>
        Type <code className="font-mono text-[0.9em]">onboard</code> after setup for a guided tour,
        or read the {TOTAL_LESSONS} lessons in your browser.{" "}
        <Link href="/learn/welcome" className={inlineLink}>
          Preview the first one
        </Link>
      </>
    ),
  },
];

function IncludedSection() {
  return (
    <Section labelledBy="included-heading">
      <div className="grid gap-x-12 gap-y-10 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
        <SectionHeading id="included-heading" title="What lands on the server">
          One <Jargon term="curl">command</Jargon> installs all of it. You do not configure anything
          by hand.
        </SectionHeading>
        <dl className="divide-y divide-border border-y border-border">
          {INCLUDED.map((item) => (
            <div
              key={item.title}
              className="grid gap-x-8 gap-y-1.5 py-5 sm:grid-cols-[minmax(0,2fr)_minmax(0,3fr)] sm:py-6"
            >
              <dt className="font-semibold leading-snug">{item.title}</dt>
              <dd className="leading-relaxed text-muted-foreground">{item.body}</dd>
            </div>
          ))}
        </dl>
      </div>
    </Section>
  );
}

const LOOP: readonly { stage: string; steps: { title: string; body: string; tools: string }[] }[] = [
  {
    stage: "Planning",
    steps: [
      {
        title: "Write the plan",
        body: "Several models criticise one markdown plan, round after round, until it stops changing.",
        tools: "Claude, GPT Pro",
      },
      {
        title: "Turn it into beads",
        body: "Small tasks, each with its context, that know which others have to come first.",
        tools: "br, bv",
      },
    ],
  },
  {
    stage: "Implementation",
    steps: [
      {
        title: "Launch the swarm",
        body: "Agents pick up ready tasks, reserve the files they need and message each other.",
        tools: "ntm, Agent Mail",
      },
      {
        title: "Review everything",
        body: "Fresh eyes on every change, a bug scanner, and a guard that blocks destructive commands.",
        tools: "ubs, dcg",
      },
    ],
  },
  {
    stage: "Memory",
    steps: [
      {
        title: "Keep what was learned",
        body: "Past sessions stay searchable, and the lessons in them become rules for the next run.",
        tools: "cass, cm",
      },
    ],
  },
];

function LoopSection() {
  return (
    <Section labelledBy="loop-heading">
      <SectionHeading id="loop-heading" title="Why it is called a flywheel">
        Each project starts with what the last one taught your agents, so the work speeds up as you
        go. Most of your own time goes into the plan.
      </SectionHeading>

      <div className="mt-12">
        <ol className="grid gap-y-10 lg:grid-cols-[2fr_2fr_1fr] lg:gap-x-6">
          {LOOP.map((group) => (
            <li key={group.stage}>
              <h3 className="border-b border-border pb-3 font-mono text-sm font-bold text-primary">
                {group.stage}
              </h3>
              <ol
                className={cn(
                  "mt-6 grid gap-x-6 gap-y-8",
                  group.steps.length > 1 && "sm:grid-cols-2",
                )}
              >
                {group.steps.map((step) => (
                  <li key={step.title} className="flex flex-col">
                    <p className="font-semibold">{step.title}</p>
                    <p className="mt-2 text-[0.9375rem] leading-relaxed text-muted-foreground">
                      {step.body}
                    </p>
                    <p className="mt-3 font-mono text-sm lg:mt-auto lg:pt-4">{step.tools}</p>
                  </li>
                ))}
              </ol>
            </li>
          ))}
        </ol>

        {/* The return path: the thing that makes it a wheel and not a pipeline. */}
        <div className="relative mt-8 flex items-end justify-center" aria-hidden="true">
          <div className="absolute inset-x-4 bottom-2.5 top-0 rounded-b-xl border-x border-b border-primary/60" />
          <svg
            viewBox="0 0 12 8"
            className="absolute -top-1.5 left-4 h-2 w-3 -translate-x-1/2 text-primary"
            fill="currentColor"
          >
            <path d="M6 0l6 8H0z" />
          </svg>
          <span className="relative mt-8 bg-background px-4 text-center text-sm text-muted-foreground">
            what they learned goes into the next plan
          </span>
        </div>
      </div>

      <p className="mt-10">
        <Link href="/flywheel" className={cn(inlineLink, "inline-flex min-h-11 items-center gap-2")}>
          See how every tool feeds the others
          <ArrowRight className="size-4" aria-hidden="true" />
        </Link>
      </p>
    </Section>
  );
}

function GuidesSection() {
  return (
    <Section labelledBy="guides-heading">
      <SectionHeading id="guides-heading" title="Learn the method" className="mb-10">
        The tools are half of it. I wrote two long guides on how I use them, starting from the plan.
      </SectionHeading>
      <GuideCovers />
    </Section>
  );
}

function StepsSection() {
  return (
    <Section labelledBy="steps-heading">
      <SectionHeading id="steps-heading" title="From laptop to working agents" className="mb-12">
        The wizard gives you one thing to do at a time, the exact command to paste, and what you
        should see when it worked. It remembers where you stopped.
      </SectionHeading>
      <SetupSteps />
      <div className="mt-12">
        <Button asChild size="lg">
          <Link href="/wizard/os-selection">Go to step 1</Link>
        </Button>
      </div>
    </Section>
  );
}

const HOST_COLUMNS = ["Your laptop", "AWS, Google Cloud, Azure", "A rented VPS"] as const;
const HOST_NAMES_SHORT = ["Your laptop", "Big clouds", "Rented VPS"] as const;
const HOST_ROWS: readonly { question: string; answers: readonly [string, string, string] }[] = [
  {
    question: "Room for 10+ agents",
    answers: [
      "Rarely. Each agent uses about 2 GB, so you want 48 to 64 GB.",
      "Yes, at any size you like.",
      "Yes. 64 GB is a standard plan.",
    ],
  },
  {
    question: "Works while you sleep",
    answers: ["Only with the lid open.", "Yes.", "Yes, day and night."],
  },
  {
    question: "What it costs",
    answers: [
      "Your battery, and everything else you were running.",
      "3 to 5 times more, billed by the hour.",
      `About $${VPS_PRICE} a month, flat.`,
    ],
  },
];

function WhyVpsSection() {
  return (
    <Section labelledBy="vps-heading">
      <SectionHeading id="vps-heading" title="Why rent a server?">
        Agents need memory, and they need a machine that stays on. A{" "}
        <Jargon term="vps">VPS</Jargon> is the cheapest way to get both.
      </SectionHeading>

      <table className="mt-10 w-full border-collapse text-left max-md:hidden">
        <thead>
          <tr className="border-b border-border font-mono text-sm">
            <td className="w-1/4" />
            {HOST_COLUMNS.map((name, i) => (
              <th
                key={name}
                scope="col"
                className={cn("w-1/4 px-5 pb-3 pt-4 font-bold", i === 2 && "bg-card text-primary")}
              >
                {name}
              </th>
            ))}
          </tr>
        </thead>
        <tbody className="divide-y divide-border">
          {HOST_ROWS.map((row) => (
            <tr key={row.question} className="align-top">
              <th scope="row" className="py-5 pr-5 font-semibold">
                {row.question}
              </th>
              {row.answers.map((answer, i) => (
                <td
                  key={answer}
                  className={cn(
                    "px-5 py-5 leading-relaxed",
                    i === 2 ? "bg-card text-foreground" : "text-muted-foreground",
                  )}
                >
                  {answer}
                </td>
              ))}
            </tr>
          ))}
        </tbody>
      </table>

      {/* On a phone the same comparison reads question by question, so the
          three answers sit next to each other instead of a screen apart. */}
      <div className="mt-8 space-y-8 md:hidden">
        {HOST_ROWS.map((row) => (
          <section key={row.question} aria-label={row.question}>
            <h3 className="font-semibold">{row.question}</h3>
            <dl className="mt-2 divide-y divide-border border-y border-border text-[0.9375rem] leading-snug">
              {row.answers.map((answer, i) => (
                <div
                  key={answer}
                  className="grid grid-cols-[6.5rem_minmax(0,1fr)] gap-x-4 py-2.5"
                >
                  <dt className={i === 2 ? "font-medium text-primary" : "text-muted-foreground"}>
                    {HOST_NAMES_SHORT[i]}
                  </dt>
                  <dd className={i === 2 ? "text-foreground" : "text-muted-foreground"}>{answer}</dd>
                </div>
              ))}
            </dl>
          </section>
        ))}
      </div>
    </Section>
  );
}

const COSTS = [
  { name: "The server", detail: "64 GB of memory, e.g. Contabo", price: `~$${VPS_PRICE}` },
  {
    name: "Claude Max",
    detail: "Claude Code, with Fable 5.2 as the lead planner. $400 buys two accounts for heavy use.",
    price: "$200",
  },
  {
    name: "ChatGPT Pro",
    detail: "GPT Pro for plan reviews, plus Codex. The lower tier is enough to start.",
    price: "$100–200",
  },
  { name: "Agent Flywheel", detail: "Every tool, lesson and script. Open source.", price: "$0" },
] as const;

const FITS = [
  "You want AI to write whole, working programs, and suggestions are not enough.",
  "App builders like Lovable have become too limiting for what you want to make.",
  "You can follow instructions one step at a time. Coding experience is optional.",
];

const DOES_NOT_FIT = [
  "You want something completely free. The AI subscriptions are a real cost.",
  "You only need the occasional snippet.",
  "You only have a phone or tablet. Setup needs a laptop or desktop.",
  "You need enterprise compliance out of the box.",
];

function CostSection() {
  return (
    <Section id="pricing" labelledBy="pricing-heading">
      <div className="grid gap-x-16 gap-y-14 lg:grid-cols-[minmax(0,3fr)_minmax(0,2fr)]">
        <div>
          <SectionHeading id="pricing-heading" title="What it costs each month">
            You pay for the server and the AI subscriptions, directly to the companies that run them.
          </SectionHeading>

          <table className="mt-8 w-full border-collapse text-left">
            <tbody className="divide-y divide-border border-y border-border">
              {COSTS.map((item) => (
                <tr key={item.name} className="align-baseline">
                  <th scope="row" className="py-4 pr-6 font-semibold">
                    {item.name}
                    <span className="mt-0.5 block text-sm font-normal leading-relaxed text-muted-foreground">
                      {item.detail}
                    </span>
                  </th>
                  <td className="whitespace-nowrap py-4 text-right font-mono text-lg tabular-nums">
                    {item.price}
                  </td>
                </tr>
              ))}
            </tbody>
            <tfoot>
              {/* Low: VPS + one Claude Max ($200) + ChatGPT Pro at $100.
                  High: VPS + two Claude Max ($400) + ChatGPT Pro at $200. */}
              <tr className="align-baseline">
                <th scope="row" className="py-5 pr-6 font-mono font-bold">
                  Total
                </th>
                <td className="whitespace-nowrap py-5 text-right font-mono text-xl font-bold tabular-nums text-primary">
                  {`$${VPS_PRICE + 300}–$${VPS_PRICE + 600}`}
                </td>
              </tr>
            </tfoot>
          </table>
        </div>

        <div id="is-this-for-you" className="scroll-mt-24 space-y-10 lg:pt-1">
          <FitList title="A good fit if" mark="✓" tone="text-green" items={FITS} />
          <FitList title="Not for you if" mark="✕" tone="text-destructive" items={DOES_NOT_FIT} />
        </div>
      </div>
    </Section>
  );
}

function FitList({
  title,
  mark,
  tone,
  items,
}: {
  title: string;
  mark: string;
  tone: string;
  items: readonly string[];
}) {
  return (
    <div>
      <h3 className="font-mono text-lg font-bold tracking-tight">{title}</h3>
      <ul className="mt-4 space-y-3">
        {items.map((item) => (
          <li key={item} className="grid grid-cols-[1.75rem_minmax(0,1fr)] leading-relaxed">
            <span aria-hidden="true" className={cn("font-mono", tone)}>
              {mark}
            </span>
            <span className="text-muted-foreground">{item}</span>
          </li>
        ))}
      </ul>
    </div>
  );
}

function AboutSection() {
  return (
    <Section labelledBy="about-heading">
      <div className="grid gap-x-12 gap-y-8 md:grid-cols-[13rem_minmax(0,1fr)] lg:grid-cols-[17rem_minmax(0,1fr)]">
        <Image
          src="/je_headshot.jpg"
          alt="Jeffrey Emanuel"
          width={544}
          height={680}
          sizes="(max-width: 768px) 128px, 272px"
          loading="lazy"
          className="aspect-[4/5] w-32 rounded-lg object-cover object-top md:w-full"
        />
        <div>
          <SectionHeading id="about-heading" title="Who made this, and why is it free?" />
          <div className="mt-6 max-w-2xl space-y-5 text-lg leading-relaxed text-muted-foreground">
            <p>
              I&apos;m{" "}
              <a
                href="https://jeffreyemanuel.com/"
                target="_blank"
                rel="noopener noreferrer"
                className={inlineLink}
              >
                Jeffrey Emanuel
              </a>
              . I built this because friends, older relatives and strangers on the internet kept
              asking me to help them get started with using AI for software development.
            </p>
            <p>
              I wanted one place I could send people that would take them from soup to nuts, even if
              they have almost no computer expertise, just motivation and desire.
            </p>
            <p>
              It is also how I share my own tools. I built them to move faster in my consulting work
              with private equity and hedge funds, and they are all free and{" "}
              <Jargon term="open-source">open source</Jargon>.
            </p>
          </div>
          <p className="mt-6 flex flex-wrap gap-x-7">
            <a
              href="https://x.com/doodlestein"
              target="_blank"
              rel="noopener noreferrer"
              className={cn(inlineLink, "inline-flex min-h-11 items-center")}
            >
              Follow me on X
            </a>
            <a
              href="https://github.com/Dicklesworthstone"
              target="_blank"
              rel="noopener noreferrer"
              className={cn(inlineLink, "inline-flex min-h-11 items-center")}
            >
              See my projects on GitHub
            </a>
          </p>
        </div>
      </div>
    </Section>
  );
}

function ClosingSection() {
  return (
    <Section labelledBy="closing-heading">
      <div className="grid gap-x-12 gap-y-8 lg:grid-cols-[minmax(0,1fr)_minmax(0,2fr)]">
        <div>
          <SectionHeading id="closing-heading" title="Ready when you are">
            The first question is which computer you have.
          </SectionHeading>
          <Button asChild size="lg" className="mt-7 max-sm:w-full">
            <Link href="/wizard/os-selection">Set up my server</Link>
          </Button>
        </div>
        <ul className="grid content-start gap-x-8 sm:grid-cols-3">
          {OTHER_WAYS_IN.map((way) => (
            <li key={way.href} className="border-t border-border">
              <Link
                href={way.href}
                className="group block h-full py-5 focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring"
              >
                <span className="flex items-center justify-between gap-3 font-semibold transition-colors group-hover:text-primary">
                  {way.title}
                  <ArrowRight
                    aria-hidden="true"
                    className="size-4 shrink-0 text-primary transition-transform group-hover:translate-x-1"
                  />
                </span>
                <span className="mt-1.5 block text-[0.9375rem] leading-relaxed text-muted-foreground">
                  {way.detail}
                </span>
              </Link>
            </li>
          ))}
        </ul>
      </div>
    </Section>
  );
}

export default function HomePage() {
  return (
    <div className="min-h-screen bg-background text-foreground">
      <SiteHeader themeable />
      <main id="main-content" tabIndex={-1}>
        <Hero />
        <IncludedSection />
        <LoopSection />
        <StepsSection />
        <WhyVpsSection />
        <CostSection />
        <GuidesSection />
        <AboutSection />
        <ClosingSection />
      </main>
      <SiteFooter />
    </div>
  );
}
