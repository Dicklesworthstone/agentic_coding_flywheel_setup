"use client";

import { Check, ChevronDown, Copy } from "lucide-react";
import Link from "next/link";
import { type ReactNode, useEffect, useId, useRef, useState } from "react";
import { CommandCard } from "@/components/command-card";
import { Jargon } from "@/components/jargon";
import { PageIntro } from "@/components/site/page-intro";
import { SiteFooter } from "@/components/site/site-footer";
import { SiteHeader } from "@/components/site/site-header";
import { CopyStatus } from "@/components/ui/code-block";
import { COMPLETE_GUIDE_MODELS as MODELS } from "@/lib/complete-guide";
import { useCopyFeedback } from "@/lib/hooks/useCopyFeedback";
import { cn } from "@/lib/utils";
import { VPS_TOP_PICK } from "@/lib/vpsProviders";

const inlineLink =
  "font-medium text-primary underline decoration-primary/40 underline-offset-4 transition-colors hover:decoration-primary focus-visible:rounded-sm focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-ring";

const insetFocus =
  "focus-visible:outline-hidden focus-visible:ring-2 focus-visible:ring-inset focus-visible:ring-ring";

// ============================================================
// CONTENTS
// ============================================================

const CONTENTS = [
  { id: "short-version", label: "The short version" },
  { id: "before-you-start", label: "Before you start" },
  { id: "phase-1", number: 1, label: "Ideation and the plan" },
  { id: "phase-2", number: 2, label: "Task breakdown" },
  { id: "phase-3", number: 3, label: "Implementation" },
  { id: "phase-4", number: 4, label: "Review and testing" },
  { id: "phase-5", number: 5, label: "Deploy and maintain" },
  { id: "daily", label: "Daily maintenance" },
  { id: "queue", label: "Queued prompts in Codex" },
  { id: "prompt-library", label: "Prompt library" },
  { id: "stack", label: "Project stack" },
] as const satisfies readonly { id: string; number?: number; label: string }[];

type SectionId = (typeof CONTENTS)[number]["id"];

/** The last section to have started above a line a quarter of the way down the window. */
function useCurrentSection(): SectionId {
  const [current, setCurrent] = useState<SectionId>(CONTENTS[0].id);

  useEffect(() => {
    if (typeof IntersectionObserver === "undefined") return;
    // The observer only says that a section crossed the line. Which one is
    // current is measured, because a jump back to the top leaves none on it.
    const observer = new IntersectionObserver(
      () => {
        let started: SectionId = CONTENTS[0].id;
        for (const { id } of CONTENTS) {
          const top = document.getElementById(id)?.getBoundingClientRect().top;
          if (top !== undefined && top <= window.innerHeight * 0.26) started = id;
        }
        setCurrent(started);
      },
      { rootMargin: "-25% 0px -74% 0px" },
    );
    for (const { id } of CONTENTS) {
      const section = document.getElementById(id);
      if (section) observer.observe(section);
    }
    return () => observer.disconnect();
  }, []);

  return current;
}

function ContentsColumn() {
  const current = useCurrentSection();

  return (
    <nav aria-label="On this page" className="max-lg:hidden">
      <ol className="sticky top-24 border-l border-border">
        {CONTENTS.map((entry) => {
          const active = entry.id === current;
          return (
            <li key={entry.id}>
              <a
                href={`#${entry.id}`}
                aria-current={active ? "true" : undefined}
                className={cn(
                  "-ml-px flex gap-2 border-l-2 py-1.5 pl-4 text-sm leading-snug transition-colors",
                  insetFocus,
                  active
                    ? "border-primary font-medium text-foreground"
                    : "border-transparent text-muted-foreground hover:text-foreground",
                )}
              >
                {"number" in entry && <span className="font-mono">{entry.number}</span>}
                {entry.label}
              </a>
            </li>
          );
        })}
      </ol>
    </nav>
  );
}

function ContentsDisclosure() {
  return (
    <details className="group border-y border-border lg:hidden">
      <DisclosureSummary>On this page</DisclosureSummary>
      <nav aria-label="On this page">
        <ol className="pb-3 sm:columns-2">
          {CONTENTS.map((entry) => (
            <li key={entry.id}>
              <a
                href={`#${entry.id}`}
                className={cn("flex min-h-11 items-center gap-2 text-primary", insetFocus)}
              >
                {"number" in entry && <span className="font-mono text-sm">{entry.number}</span>}
                {entry.label}
              </a>
            </li>
          ))}
        </ol>
      </nav>
    </details>
  );
}

// ============================================================
// PIECES OF THE PROCEDURE
// ============================================================

function DisclosureSummary({ children }: { children: ReactNode }) {
  return (
    <summary
      className={cn(
        "flex min-h-12 cursor-pointer list-none items-center justify-between gap-4 rounded-sm py-3 font-medium transition-colors hover:text-primary [&::-webkit-details-marker]:hidden",
        insetFocus,
      )}
    >
      <span className="min-w-0">{children}</span>
      <ChevronDown
        aria-hidden="true"
        className="size-4 shrink-0 text-muted-foreground transition-transform group-open:rotate-180"
      />
    </summary>
  );
}

function Section({
  id,
  phase,
  title,
  children,
}: {
  id: SectionId;
  phase?: number;
  title: string;
  children: ReactNode;
}) {
  return (
    <section
      id={id}
      aria-labelledby={`${id}-heading`}
      className="scroll-mt-24 pb-16 sm:pb-24"
    >
      <h2
        id={`${id}-heading`}
        className="font-mono text-2xl font-bold leading-[1.2] tracking-[-0.04em]"
      >
        {phase !== undefined && <span className="text-primary max-sm:block">Phase {phase} </span>}
        {title}
      </h2>
      <div className="mt-4 text-muted-foreground">{children}</div>
    </section>
  );
}

function Lead({ children }: { children: ReactNode }) {
  return <p className="max-w-2xl leading-relaxed">{children}</p>;
}

function SubHeading({ children }: { children: ReactNode }) {
  return <h3 className="mt-9 text-lg font-semibold text-foreground">{children}</h3>;
}

function Steps({ children }: { children: ReactNode }) {
  return <ol className="mt-8 space-y-9">{children}</ol>;
}

/** The number hangs in the margin on wide screens; a phone keeps the full width for the text. */
function Step({ number, title, children }: { number: number; title: string; children: ReactNode }) {
  return (
    <li className="relative sm:pl-10">
      <h3 className="text-lg font-semibold leading-snug text-foreground">
        <span
          aria-hidden="true"
          className="mr-2.5 font-mono font-bold text-primary sm:absolute sm:left-0 sm:mr-0"
        >
          {number}
        </span>
        {title}
      </h3>
      <div className="mt-2 space-y-4 leading-relaxed [&>p]:max-w-2xl">{children}</div>
    </li>
  );
}

function Code({ children }: { children: ReactNode }) {
  return (
    <code className="rounded-sm bg-muted px-1 py-0.5 font-mono text-[0.875em] text-foreground">
      {children}
    </code>
  );
}

/** An aside. Amber is for the ones that can cost you work. */
function Note({
  label,
  caution = false,
  children,
}: {
  label: string;
  caution?: boolean;
  children: ReactNode;
}) {
  return (
    <p
      className={cn(
        "max-w-2xl border-l-2 pl-4 leading-relaxed",
        caution ? "border-amber" : "border-border",
      )}
    >
      <strong className={cn("font-semibold", caution ? "text-amber" : "text-foreground")}>
        {label}
      </strong>{" "}
      {children}
    </p>
  );
}

function MoreList({ children }: { children: ReactNode }) {
  return <div className="mt-9 divide-y divide-border border-y border-border">{children}</div>;
}

function More({ title, children }: { title: string; children: ReactNode }) {
  return (
    <details className="group">
      <DisclosureSummary>
        <span className="text-foreground">{title}</span>
      </DisclosureSummary>
      <div className="max-w-2xl space-y-3 pb-5 leading-relaxed">{children}</div>
    </details>
  );
}

/** Name on the left, meaning on the right, on a phone too. */
function Facts({ rows }: { rows: readonly { name: string; detail: string }[] }) {
  return (
    <dl className="mt-5 divide-y divide-border border-y border-border">
      {rows.map((row) => (
        <div
          key={row.name}
          className="grid grid-cols-[7rem_minmax(0,1fr)] items-baseline gap-x-3 py-2.5 sm:grid-cols-[14.5rem_minmax(0,1fr)]"
        >
          <dt className="font-medium text-foreground">{row.name}</dt>
          <dd className="text-[0.9375rem] leading-relaxed">{row.detail}</dd>
        </div>
      ))}
    </dl>
  );
}

// ============================================================
// THINGS TO COPY
// ============================================================

/** Copy in a row of its own: an icon the size of a thumb. */
function CopyIconButton({ text, label }: { text: string; label: string }) {
  const { state, copied, copy } = useCopyFeedback();

  return (
    <span className="shrink-0 text-right">
      <button
        type="button"
        onClick={() => void copy(text)}
        aria-label={copied ? "Copied!" : label}
        className={cn(
          "inline-flex size-11 items-center justify-center rounded-md text-muted-foreground transition-colors hover:bg-muted hover:text-foreground",
          insetFocus,
        )}
      >
        {copied ? (
          <Check className="size-4 text-green" aria-hidden="true" />
        ) : (
          <Copy className="size-4" aria-hidden="true" />
        )}
      </button>
      <CopyStatus state={state} className="max-w-32" />
    </span>
  );
}

/** Prompts up to this length are shown whole beside their button, except on a phone. */
const SHORT_PROMPT = 300;

/** A prompt at the point where you need it. Same frame as CommandCard. */
function Prompt({ label, text }: { label: string; text: string }) {
  const [open, setOpen] = useState(false);
  const { state, copied, copy } = useCopyFeedback();
  const textRef = useRef<HTMLParagraphElement>(null);
  const textId = useId();
  const short = text.length <= SHORT_PROMPT;

  return (
    <div className="overflow-hidden rounded-lg border border-border bg-card">
      <div className={cn("flex flex-col", short && "sm:flex-row")}>
        <div className="min-w-0 flex-1 px-4 py-3.5">
          <p
            ref={textRef}
            id={textId}
            className={cn(
              "whitespace-pre-wrap break-words font-mono text-[0.8125rem] leading-relaxed text-foreground",
              !open && (short ? "max-sm:line-clamp-3" : "line-clamp-3"),
            )}
          >
            {text}
          </p>
        </div>
        <div
          className={cn(
            "flex shrink-0 items-stretch border-t border-border",
            short && "sm:border-t-0",
          )}
        >
          <button
            type="button"
            onClick={() => setOpen(!open)}
            aria-expanded={open}
            aria-controls={textId}
            aria-label={`${open ? "Show less" : "Show the whole prompt"}: ${label}`}
            className={cn(
              "min-h-11 flex-1 px-4 text-left text-sm font-medium transition-colors hover:text-foreground",
              insetFocus,
              short && "sm:hidden",
            )}
          >
            {open ? "Show less" : "Show the whole prompt"}
          </button>
          <button
            type="button"
            onClick={() => void copy(text, { selectOnFailure: textRef.current })}
            aria-label={copied ? "Copied!" : `Copy prompt: ${label}`}
            className={cn(
              "inline-flex min-h-11 min-w-26 items-center justify-center gap-2 border-l border-border px-4 text-sm font-semibold transition-colors hover:bg-muted",
              insetFocus,
              copied ? "text-green" : "text-primary",
            )}
          >
            {copied ? (
              <Check className="size-4" aria-hidden="true" />
            ) : (
              <Copy className="size-4" aria-hidden="true" />
            )}
            {copied ? "Copied" : "Copy"}
          </button>
        </div>
      </div>
      <CopyStatus state={state} className="border-t border-border px-4 py-2" />
    </div>
  );
}

/** A prompt in a list: open it to read, or copy it straight away. */
function PromptRow({
  label,
  desc,
  prompt,
  commandKey,
  number,
}: {
  label: string;
  desc?: string;
  prompt: string;
  commandKey?: string;
  number?: number;
}) {
  const [open, setOpen] = useState(false);
  const panelId = useId();

  return (
    <li>
      <div className="flex items-center gap-1">
        <button
          type="button"
          onClick={() => setOpen(!open)}
          aria-expanded={open}
          aria-controls={panelId}
          // A named group: the library puts these rows inside a <details class="group">,
          // and a plain group-hover would light up every row under the pointer's group.
          className={cn(
            "group/row flex min-h-12 min-w-0 flex-1 items-start gap-3 rounded-sm py-3 text-left",
            insetFocus,
          )}
        >
          {number === undefined ? (
            <ChevronDown
              aria-hidden="true"
              className={cn("mt-1 size-4 shrink-0 transition-transform", !open && "-rotate-90")}
            />
          ) : (
            <span className="w-4 shrink-0 font-mono text-sm font-bold leading-6 text-primary">
              {number}
            </span>
          )}
          <span className="min-w-0 flex-1">
            <span className="justify-between gap-x-4 sm:flex sm:items-baseline">
              <span className="font-medium text-foreground transition-colors group-hover/row:text-primary">
                {label}
              </span>
              {commandKey && <code className="font-mono text-xs max-sm:block">{commandKey}</code>}
            </span>
            {desc && <span className="block text-sm leading-relaxed">{desc}</span>}
          </span>
          {number !== undefined && (
            <ChevronDown
              aria-hidden="true"
              className={cn("mt-1 size-4 shrink-0 transition-transform", open && "rotate-180")}
            />
          )}
        </button>
        <CopyIconButton text={prompt} label={`Copy prompt: ${label}`} />
      </div>
      <div id={panelId} hidden={!open} className="pb-5 pl-7">
        <p className="max-w-2xl whitespace-pre-wrap break-words border-l-2 border-border pl-4 font-mono text-[0.8125rem] leading-relaxed text-foreground">
          {prompt}
        </p>
      </div>
    </li>
  );
}

function PromptRows({ children }: { children: ReactNode }) {
  return <ul className="mt-5 divide-y divide-border border-y border-border">{children}</ul>;
}

/** Short commands you will type often, each with its own copy button. */
function CommandRows({ rows }: { rows: readonly { command: string; detail: string }[] }) {
  return (
    <ul className="divide-y divide-border border-y border-border">
      {rows.map((row) => (
        <li key={row.command} className="flex items-center gap-3 py-1">
          <span className="grid min-w-0 flex-1 gap-x-6 py-1 sm:grid-cols-[12rem_minmax(0,1fr)] sm:items-baseline">
            <code className="font-mono text-[0.8125rem] leading-6 text-foreground">
              <span aria-hidden="true" className="select-none text-green">
                ${" "}
              </span>
              {row.command}
            </code>
            <span className="text-[0.9375rem] leading-relaxed">{row.detail}</span>
          </span>
          <CopyIconButton text={row.command} label={`Copy command: ${row.command}`} />
        </li>
      ))}
    </ul>
  );
}

// ============================================================
// DATA
// ============================================================

const SHORT_VERSION = [
  {
    title: "Plan with several models",
    detail:
      "Claude Fable 5.2 leads, and GPT-6 Pro, GPT-6.2 Astra and Gemini 4 Neon compete. The lead merges their plans, then GPT-6 Pro reviews the result in rounds.",
  },
  { title: "Generate feature ideas", detail: "Ask for 100 ideas and look at the best 10." },
  { title: "Create the beads", detail: "Turn the plan into small tasks that document themselves." },
  { title: "Review the beads", detail: "Keep iterating in “plan space” before implementing." },
  {
    title: "Launch the swarm",
    detail: "Several agents work in parallel and coordinate through Agent Mail.",
  },
  {
    title: "Review and test",
    detail: "Fresh reviews, peer reviews, UBS bug scans and full tests.",
  },
  { title: "Ship", detail: "Deploy to Vercel, then iterate daily with the autopilot prompts." },
] as const;

const COSTS = [
  { name: "The server", detail: `About $${VPS_TOP_PICK.recommended.priceUSD} a month for 64 GB` },
  { name: "Claude Max", detail: "1 to 5, $200 a month each" },
  { name: "ChatGPT Pro", detail: "1 to 5, from $100 a month each" },
  { name: "Google", detail: "An account with Antigravity access" },
] as const;

const CLOUD_SERVICES = [
  { name: "Cloudflare", purpose: "Domain purchase, DNS, CDN", tool: "wrangler" },
  { name: "Vercel", purpose: "Frontend hosting and deployment", tool: "vercel" },
  { name: "Supabase", purpose: "Database, auth, storage", tool: "supabase" },
  {
    name: "Google Cloud",
    purpose: "Analytics (GA4). gcloud is not installed by ACFS",
    tool: "gcloud",
  },
] as const;

const FLYWHEEL_CYCLE = [
  { name: "NTM", detail: "Spawns agents" },
  { name: "Mail", detail: "Coordinates them" },
  { name: "Beads", detail: "Prioritizes the work" },
  { name: "SLB", detail: "Safety: a second approval" },
  { name: "DCG", detail: "Guards against destructive commands" },
  { name: "UBS", detail: "Scans for bugs" },
  { name: "CM", detail: "Remembers" },
  { name: "CASS", detail: "Searches past sessions" },
  { name: "CAAM", detail: "Switches accounts" },
  { name: "RU", detail: "Syncs repos" },
] as const;

const TECH_STACK = [
  { name: "Next.js 16", detail: "App Router with React 19" },
  { name: "TypeScript", detail: "Strict mode enabled" },
  { name: "Supabase", detail: "Postgres, auth and storage" },
  { name: "Drizzle ORM", detail: "Type-safe database access" },
  { name: "Vercel AI SDK", detail: "For AI integrations" },
  { name: "Tailwind CSS", detail: "Utility-first styling" },
  { name: "Framer Motion", detail: "Animation" },
  { name: "TanStack", detail: "Query, Router, Table, Form" },
] as const;

const TRIAGE_COMMANDS = [
  { command: "bv --robot-triage", detail: "Deterministic triage output (recommended)" },
  { command: "br ready", detail: "Beads that are ready to work on" },
  { command: "br stats", detail: "Project statistics overview" },
  { command: "br blocked", detail: "Blocked issues" },
] as const;

const COORDINATION_CALLS = [
  { name: "br update ID --status=in_progress", detail: "Claims a bead before working on it" },
  { name: "br close ID", detail: "Marks a bead complete" },
  { name: "file_reservation_paths", detail: "Reserves files to avoid conflicts" },
  { name: "send_message / fetch_inbox", detail: "Agent Mail communication" },
] as const;

// Prompts
const PROMPT_BEST_OF_ALL_WORLDS = `I asked 3 competing LLMs to do the exact same thing and they came up with pretty different plans which you can read below. I want you to REALLY carefully analyze their plans with an open mind and be intellectually honest about what they did that's better than your plan. Then I want you to come up with the best possible revisions to your plan (you should simply update your existing document for your original plan with the revisions) that artfully and skillfully blends the "best of all worlds" to create a true, ultimate, superior hybrid version of the plan that best achieves our stated goals and will work the best in real-world practice to solve the problems we are facing and our overarching goals while ensuring the extreme success of the enterprise as best as possible; you should provide me with a complete series of git-diff style changes to your original plan to turn it into the new, enhanced, much longer and detailed plan that integrates the best of all the plans with every good idea included (you don't need to mention which ideas came from which models in the final revised enhanced plan):`;

const PROMPT_100_IDEAS = `OK so now I want you to come up with your top 10 most brilliant ideas for adding extremely powerful and cool functionality that will make this system far more compelling, useful, intuitive, versatile, powerful, robust, reliable, etc for the users. Use /effort max. But be pragmatic and don't think of features that will be extremely hard to implement or which aren't necessarily worth the additional complexity burden they would introduce. But I don't want you to just think of 10 ideas: I want you to seriously think hard and come up with one HUNDRED ideas and then only tell me your 10 VERY BEST and most brilliant, clever, and radically innovative and powerful ideas.`;

const PROMPT_CREATE_BEADS = `OK so please take ALL of that and elaborate on it more and then create a comprehensive and granular set of beads for all this with tasks, subtasks, and dependency structure overlaid, with detailed comments so that the whole thing is totally self-contained and self-documenting (including relevant background, reasoning/justification, considerations, etc.-- anything we'd want our "future self" to know about the goals and intentions and thought process and how it serves the over-arching goals of the project.) Use the \`br\` tool repeatedly to create the actual beads. Use /effort max.`;

const PROMPT_REVIEW_BEADS = `Check over each bead super carefully-- are you sure it makes sense? Is it optimal? Could we change anything to make the system work better for users? If so, revise the beads. It's a lot easier and faster to operate in "plan space" before we start implementing these things! Use /effort max.`;

const PROMPT_AGENT_SWARM = `First read ALL of the AGENTS.md file and README.md file super carefully and understand ALL of both! Then use your code investigation agent mode to fully understand the code, and technical architecture and purpose of the project. Then register with MCP Agent Mail and introduce yourself to the other agents. Be sure to check your agent mail and to promptly respond if needed to any messages; then proceed meticulously with your next assigned beads, working on the tasks systematically and meticulously and tracking your progress via beads and agent mail messages. Don't get stuck in "communication purgatory" where nothing is getting done; be proactive about starting tasks that need to be done, but inform your fellow agents via messages when you do so and mark beads appropriately. When you're not sure what to do next, use the bv tool mentioned in AGENTS.md to prioritize the best beads to work on next; pick the next one that you can usefully work on and get started. Make sure to acknowledge all communication requests from other agents and that you are aware of all active agents and their names. Use /effort max.`;

const PROMPT_RANDOMLY_INSPECT = `I want you to sort of randomly explore the code files in this project, choosing code files to deeply investigate and understand and trace their functionality and execution flows through the related code files which they import or which they are imported by. Once you understand the purpose of the code in the larger context of the workflows, I want you to do a super careful, methodical, and critical check with "fresh eyes" to find any obvious bugs, problems, errors, issues, silly mistakes, etc. and then systematically and meticulously and intelligently correct them. Be sure to comply with ALL rules in AGENTS.md.`;

const PROMPT_CHECK_OTHER_AGENTS = `Ok can you now turn your attention to reviewing the code written by your fellow agents and checking for any issues, bugs, errors, problems, inefficiencies, security problems, reliability issues, etc. and carefully diagnose their underlying root causes using first-principle analysis and then fix or revise them if necessary? Don't restrict yourself to the latest commits, cast a wider net and go super deep! Use /effort max.`;

const PROMPT_FRESH_REVIEW = `Great, now I want you to carefully read over all of the new code you just wrote and other existing code you just modified with "fresh eyes" looking super carefully for any obvious bugs, errors, problems, issues, confusion, etc. Carefully fix anything you uncover.`;

const PROMPT_SCRUTINIZE_UI = `Great, now I want you to super carefully scrutinize every aspect of the application workflow and implementation and look for things that just seem sub-optimal or even wrong/mistaken to you, things that could very obviously be improved from a user-friendliness and intuitiveness standpoint, places where our UI/UX could be improved and polished to be slicker, more visually appealing, and more premium feeling and just ultra high quality, like Stripe-level apps.`;

const PROMPT_WORK_ON_BEADS = `OK, so start systematically and methodically and meticulously and diligently executing those remaining beads tasks that you created in the optimal logical order! Don't forget to mark beads as you work on them.`;

const PROMPT_GIT_COMMIT = `Now, based on your knowledge of the project, commit all changed files now in a series of logically connected groupings with super detailed commit messages for each and then push. Take your time to do it right. Don't edit the code at all. Don't commit obviously ephemeral files. Use /effort max.`;

const PROMPT_NEXT_BEAD = `Pick the next bead you can actually do usefully now and start coding on it immediately; communicate what you're working on to your fellow agents and mark beads appropriately as you work. And respond to any agent mail messages you've received.`;

const PROMPT_ANALYZE_BEADS = `Re-read AGENTS.md first. Then, can you try using bv to get some insights on what each agent should most usefully work on? Then share those insights with the other agents via agent mail and strongly suggest in your messages the optimal work for each one and explain how/why you came up with that using bv. Use /effort max.`;

const PROMPT_LEVERAGE_TANSTACK = `Ok I want you to look through the ENTIRE project and look for areas where, if we leveraged one of the many TanStack libraries (e.g., query, table, forms, etc), we could make part of the code much better, simpler, more performant, more maintainable, elegant, shorter, more reliable, etc.`;

const PROMPT_BUILD_UI_UX = `I also want you to do a spectacular job building absolutely world-class UI/UX components, with an intense focus on making the most visually appealing, user-friendly, intuitive, slick, polished, "Stripe level" of quality UI/UX possible for this that leverages the good libraries that are already part of the project.`;

const PROMPT_FIX_BUG = `I want you to very carefully diagnose and then fix the root underlying cause of the bugs/errors shown here, but fix them FOR REAL, not a superficial "bandaid" fix! Here are the details:`;

const PROMPT_CHECK_ORM_SCHEMAS = `Now reread AGENTS.md, read your README.md, and then I want you to use /effort max to super carefully and critically read the entire data ORM schema/models and look for any issues or problems, conceptual mistakes, logical errors, or anything that doesn't fit your understanding of the business strategy and accepted best practices for the design and architecture of databases for these sorts of ecommerce/saas projects/companies.`;

const PROMPT_APPLY_UBS = `Read about the ubs tool in AGENTS.md. Now run UBS and investigate and fix literally every single UBS issue once you determine (after reasoned consideration and close inspection) that it's legit.`;

const PROMPT_USE_DCG = `Before running any destructive command, use DCG to test it. If DCG blocks, propose a safer alternative and proceed only when explicitly approved. Also verify the hook is installed with dcg doctor.`;

const PROMPT_CREATE_TESTS = `Do we have full unit test coverage without using mocks/fake stuff? What about complete e2e integration test scripts with great, detailed logging? If not, then create a comprehensive and granular set of beads for all this with tasks, subtasks, and dependency structure overlaid with detailed comments.`;

const PROMPT_COMPLETE_DOCS = `Now I need you to look through the existing documentation in our docusaurus site here and look for the (many, many) instances of functionality in our project that are not described or explained at all yet (or explained inadequately) in the docusaurus site, and then create and expand the documentation in the site to cover these in an exhaustive, intuitive, helpful, useful, pragmatic way. Don't just make a dump of methods, parameters, etc. Add actually well-written narrative explaining what the stuff does, how it is organized, etc. to help another developer understand how it all works so that they can usefully contribute to the system.`;

const PROMPT_IMPROVE_README = `What else can we put in there to make the README longer and more detailed about what we built, why it's useful, how it works, the algorithms/design principles used, etc. This is incremental NEW content, not replacement for what is there already.`;

const PROMPT_DO_GH_FLOW = `Do all the GitHub stuff: commit, deploy, create tag, bump version, release, monitor gh actions, compute checksums, etc.`;

const PROMPT_DO_ALL_OF_IT = `OK, please do ALL of that now. Track work via br beads (no markdown TODO lists): create/claim/update/close beads as you go so nothing gets lost, and keep communicating via Agent Mail when you start/finish work.`;

const PROMPT_CHECK_MAIL = `Be sure to check your agent mail and to promptly respond if needed to any messages, and also acknowledge any contact requests; make sure you know the names of all active agents using the MCP Agent Mail system.`;

const PROMPT_INTRODUCE_TO_AGENTS = `Before doing anything else, read ALL of AGENTS.md, then register with MCP Agent Mail and introduce yourself to the other agents.`;

const PROMPT_START_WITH_MAIL = `Be sure to check your agent mail and to promptly respond if needed to any messages; then proceed meticulously with your next assigned beads, working on the tasks systematically and meticulously and tracking your progress via beads and agent mail messages. Don't get stuck in "communication purgatory" where nothing is getting done; be proactive about starting tasks that need to be done, but inform your fellow agents via messages when you do so and mark beads appropriately. When you're really not sure what to do, pick the next bead that you can usefully work on and get started. Make sure to acknowledge all communication requests from other agents and that you are aware of all active agents and their names. Use /effort max.`;

const PROMPT_READ_AND_INVESTIGATE = `First read ALL of the AGENTS.md file and README.md file super carefully and understand ALL of both! Then use your code investigation agent mode to fully understand the code, and technical architecture and purpose of the project.`;

const PROMPT_REREAD_AGENTS = `Reread AGENTS.md so it's still fresh in your mind.`;

const PROMPT_USE_BV = `Use bv with the robot flags (see AGENTS.md for info on this) to find the most impactful bead(s) to work on next and then start on it. Remember to mark the beads appropriately and communicate with your fellow agents.`;

// Organized prompt library. The keys double as command names in the NTM palette.
const PROMPT_LIBRARY = [
  {
    title: "Analysis and review",
    prompts: [
      {
        key: "fresh_review",
        label: "Fresh Review",
        prompt: PROMPT_FRESH_REVIEW,
        desc: "Self-review new code for bugs",
      },
      {
        key: "check_other_agents",
        label: "Check Other Agents",
        prompt: PROMPT_CHECK_OTHER_AGENTS,
        desc: "Peer review agent work",
      },
      {
        key: "randomly_inspect",
        label: "Randomly Inspect",
        prompt: PROMPT_RANDOMLY_INSPECT,
        desc: "Deep code exploration",
      },
      {
        key: "scrutinize_ui",
        label: "Scrutinize UI/UX",
        prompt: PROMPT_SCRUTINIZE_UI,
        desc: "Polish to Stripe-level quality",
      },
      {
        key: "check_orm",
        label: "Check ORM/Schemas",
        prompt: PROMPT_CHECK_ORM_SCHEMAS,
        desc: "Review database design",
      },
      {
        key: "apply_ubs",
        label: "Apply UBS",
        prompt: PROMPT_APPLY_UBS,
        desc: "Run bug scanner and fix all issues",
      },
      {
        key: "use_dcg",
        label: "Use DCG",
        prompt: PROMPT_USE_DCG,
        desc: "Block destructive commands pre-execution",
      },
    ],
  },
  {
    title: "Coding and development",
    prompts: [
      {
        key: "fix_bug",
        label: "Fix Bug",
        prompt: PROMPT_FIX_BUG,
        desc: "Diagnose and fix root cause",
      },
      {
        key: "create_tests",
        label: "Create Tests",
        prompt: PROMPT_CREATE_TESTS,
        desc: "Comprehensive test coverage",
      },
      {
        key: "leverage_tanstack",
        label: "Leverage TanStack",
        prompt: PROMPT_LEVERAGE_TANSTACK,
        desc: "Use TanStack libs where beneficial",
      },
      {
        key: "build_ui_ux",
        label: "Build UI/UX",
        prompt: PROMPT_BUILD_UI_UX,
        desc: "World-class component development",
      },
    ],
  },
  {
    title: "Planning and execution",
    prompts: [
      {
        key: "combine_plans",
        label: "Combine Plans",
        prompt: PROMPT_BEST_OF_ALL_WORLDS,
        desc: "Synthesize best of 3 AI plans",
      },
      {
        key: "100_ideas",
        label: "Generate Ideas",
        prompt: PROMPT_100_IDEAS,
        desc: "Think of 100, show best 10",
      },
      {
        key: "create_beads",
        label: "Create Beads",
        prompt: PROMPT_CREATE_BEADS,
        desc: "Transform plan into tasks",
      },
      {
        key: "improve_beads",
        label: "Improve Beads",
        prompt: PROMPT_REVIEW_BEADS,
        desc: "Iterate in “plan space”",
      },
      {
        key: "work_on_beads",
        label: "Work on Beads",
        prompt: PROMPT_WORK_ON_BEADS,
        desc: "Execute tasks in order",
      },
      {
        key: "next_bead",
        label: "Next Bead",
        prompt: PROMPT_NEXT_BEAD,
        desc: "Pick and start next task",
      },
      {
        key: "use_bv",
        label: "Use BV",
        prompt: PROMPT_USE_BV,
        desc: "Find most impactful bead",
      },
      {
        key: "analyze_beads",
        label: "Analyze & Allocate",
        prompt: PROMPT_ANALYZE_BEADS,
        desc: "Distribute work to agents",
      },
      {
        key: "do_all",
        label: "Do All Of It",
        prompt: PROMPT_DO_ALL_OF_IT,
        desc: "Execute everything with tracking",
      },
    ],
  },
  {
    title: "Agent coordination",
    prompts: [
      {
        key: "new_agent",
        label: "New Agent",
        prompt: PROMPT_AGENT_SWARM,
        desc: "Initialize and join swarm",
      },
      {
        key: "introduce",
        label: "Introduce",
        prompt: PROMPT_INTRODUCE_TO_AGENTS,
        desc: "Register with Agent Mail",
      },
      {
        key: "check_mail",
        label: "Check Mail",
        prompt: PROMPT_CHECK_MAIL,
        desc: "Process agent messages",
      },
      {
        key: "start_with_mail",
        label: "Start With Mail",
        prompt: PROMPT_START_WITH_MAIL,
        desc: "Check mail then work",
      },
    ],
  },
  {
    title: "Git and operations",
    prompts: [
      {
        key: "git_commit",
        label: "Git Commit",
        prompt: PROMPT_GIT_COMMIT,
        desc: "Smart grouped commits + push",
      },
      {
        key: "gh_flow",
        label: "GH Flow",
        prompt: PROMPT_DO_GH_FLOW,
        desc: "Full GitHub workflow",
      },
    ],
  },
  {
    title: "Investigation",
    prompts: [
      {
        key: "read_investigate",
        label: "Read & Investigate",
        prompt: PROMPT_READ_AND_INVESTIGATE,
        desc: "Deep project understanding",
      },
      {
        key: "reread_agents",
        label: "Reread AGENTS.md",
        prompt: PROMPT_REREAD_AGENTS,
        desc: "Refresh context",
      },
    ],
  },
  {
    title: "Documentation",
    prompts: [
      {
        key: "complete_docs",
        label: "Complete Docs",
        prompt: PROMPT_COMPLETE_DOCS,
        desc: "Expand Docusaurus site",
      },
      {
        key: "improve_readme",
        label: "Improve README",
        prompt: PROMPT_IMPROVE_README,
        desc: "Add incremental content",
      },
    ],
  },
] as const;

const DAILY_PROMPTS = [
  {
    label: "Random code inspection",
    prompt: PROMPT_RANDOMLY_INSPECT,
    desc: "Agents pick files at random and trace what they do.",
  },
  {
    label: "Peer review agent work",
    prompt: PROMPT_CHECK_OTHER_AGENTS,
    desc: "Agents check what the other agents wrote.",
  },
  {
    label: "UI/UX polish pass",
    prompt: PROMPT_SCRUTINIZE_UI,
    desc: `For when you are dissatisfied but lack the energy to engage directly. Use it with ${MODELS.claudeExecutor} at xhigh effort or ${MODELS.codexExecutor} at persistent effort.`,
  },
] as const;

const QUEUE = [
  { label: "Scrutinize and find improvements", prompt: PROMPT_SCRUTINIZE_UI },
  { label: "Turn the suggestions into beads", prompt: PROMPT_CREATE_BEADS },
  { label: "Review the beads", prompt: PROMPT_REVIEW_BEADS },
  { label: "Execute the beads", prompt: PROMPT_WORK_ON_BEADS },
  { label: "A couple of “proceed” messages", prompt: "proceed" },
  { label: "Final fresh review", prompt: PROMPT_FRESH_REVIEW },
  { label: "Commit everything", prompt: PROMPT_GIT_COMMIT },
] as const;

// ============================================================
// SECTIONS
// ============================================================

function ShortVersion() {
  return (
    <Section id="short-version" title="The short version">
      <Lead>
        Every project goes round the same loop. Planning comes first, in two halves: the markdown
        plan, then the beads. After that come implementation, review, testing, deployment and
        maintenance.
      </Lead>
      <ol className="mt-7 divide-y divide-border border-y border-border">
        {SHORT_VERSION.map((step, i) => (
          <li
            key={step.title}
            className="grid grid-cols-[1.75rem_minmax(0,1fr)] gap-y-0.5 py-3 sm:grid-cols-[2.5rem_14.5rem_minmax(0,1fr)] sm:items-baseline"
          >
            <span aria-hidden="true" className="font-mono text-sm font-bold leading-6 text-primary">
              {i + 1}
            </span>
            <span className="font-medium text-foreground">{step.title}</span>
            <span className="text-[0.9375rem] leading-relaxed max-sm:col-start-2">
              {step.detail}
            </span>
          </li>
        ))}
      </ol>
    </Section>
  );
}

function BeforeYouStart() {
  return (
    <Section id="before-you-start" title="Before you start">
      <Lead>
        Two things to settle first: what you are paying for each month, and that every agent on the
        server is signed in.
      </Lead>

      <SubHeading>What to pay for</SubHeading>
      <Facts rows={COSTS} />
      <p className="mt-4 max-w-2xl leading-relaxed">
        Start with one subscription for each agent family. Add more as you see a return.
      </p>

      <SubHeading>Sign in the agents</SubHeading>
      <p className="mb-4 mt-2 max-w-2xl leading-relaxed">
        Once Part One is complete, run this wizard. It signs in your coding agents and logs in to
        the cloud CLIs:
      </p>
      <CommandCard command="acfs services-setup" />

      <MoreList>
        <More title="Which cloud services?">
          <dl className="divide-y divide-border">
            {CLOUD_SERVICES.map((service) => (
              <div key={service.name} className="py-2 first:pt-0">
                <dt className="flex flex-wrap items-baseline gap-x-3 font-medium text-foreground">
                  {service.name}
                  <code className="font-mono text-[0.8125rem] font-normal text-muted-foreground">
                    {service.tool}
                  </code>
                </dt>
                <dd className="text-[0.9375rem]">{service.purpose}</dd>
              </div>
            ))}
          </dl>
        </More>
        <More title="Why is this a separate script?">
          <p>
            The main Agent Flywheel installer focuses on development tools. This second script
            handles agent sign-in and cloud services, which need your own accounts and API keys.
            Running them separately keeps the first setup fast.
          </p>
        </More>
        <More title="Supabase on a server with only IPv4">
          <p>
            Some Supabase projects expose the direct Postgres host over IPv6 only. If your VPS or
            network is IPv4-only, use the Supabase pooler connection string instead, or upgrade or
            configure networking for direct IPv4.
          </p>
        </More>
        <More title="The ten tools you will meet">
          <p>
            Each tool helps the others. Agents spawn, coordinate, pick the next task, pass the
            safety checks (DCG and SLB), scan for bugs, remember what they learned, and search it
            the next time round.
          </p>
          <dl className="grid gap-x-10 sm:grid-cols-2">
            {FLYWHEEL_CYCLE.map((tool) => (
              <div
                key={tool.name}
                className="grid grid-cols-[4rem_minmax(0,1fr)] items-baseline border-b border-border py-2"
              >
                <dt className="font-mono text-sm font-bold text-foreground">{tool.name}</dt>
                <dd className="text-[0.9375rem] leading-snug">{tool.detail}</dd>
              </div>
            ))}
          </dl>
          <p>
            <Link href="/flywheel" className={cn(inlineLink, "inline-flex min-h-11 items-center")}>
              See how they connect
            </Link>
          </p>
        </More>
      </MoreList>
    </Section>
  );
}

function PlanPhase() {
  return (
    <Section id="phase-1" phase={1} title="Ideation and the plan">
      <Lead>
        This starts with your idea and quickly becomes agent-assisted refinement. The goal is a
        complete, self-contained plan before any code is written. As I like to put it: it&apos;s a
        lot easier and faster to operate in &ldquo;plan space&rdquo; before we start implementing.
      </Lead>

      <Steps>
        <Step number={1} title="Start with your lead planner">
          <p>
            Open Claude Code, pick Claude Fable 5.2 with <Code>/model</Code>, and set{" "}
            <Code>/effort xhigh</Code>. Describe your project in detail: what you want to build, the
            user experience, the technical requirements, and which of your earlier projects it
            should be modeled on. Ask it for a comprehensive implementation plan. This session leads
            the project from here on.
          </p>
        </Step>

        <Step number={2} title="Get competing plans">
          <p>
            Give the same prompt to GPT-6 Pro (the &ldquo;GPT Pro&rdquo; option in{" "}
            <a
              href="https://chatgpt.com"
              target="_blank"
              rel="noopener noreferrer"
              className={inlineLink}
            >
              ChatGPT
            </a>
            , on any ChatGPT Pro plan), to GPT-6.2 Astra in Codex, and to Gemini 4 Neon in
            Antigravity, without showing any of them the other plans. Each model family has its own
            tastes and blind spots, so the plans come out quite different.
          </p>
        </Step>

        <Step number={3} title="Merge the best of all of them">
          <p>Give all the competing plans to the lead with this prompt:</p>
          <Prompt label="Combine plans" text={PROMPT_BEST_OF_ALL_WORLDS} />
          <Note label="Do more than one pass.">
            I had it carefully go over everything an additional two passes, and it found some small
            oversights in each pass.
          </Note>
        </Step>

        <Step number={4} title="Refine it with GPT Pro">
          <p>
            Paste the merged plan into a fresh GPT-6 Pro conversation and ask for its best revisions
            as git-diff style changes, each with its rationale. Paste the answer into the lead and
            have it integrate the revisions in place, saying which it agrees with and which it
            rejects.
          </p>
          <p>
            Start a fresh conversation for each round. A simple plan mostly converges after about
            five rounds; I usually do at least 8 to 10, and stop when the changes devolve into
            minutiae.
          </p>
        </Step>

        <Step number={5} title="Ask for better ideas">
          <p>This prompt draws out features you would not have thought of:</p>
          <Prompt label="Generate ideas" text={PROMPT_100_IDEAS} />
          <p>Repeat it three or more times. The best ideas build on each other.</p>
        </Step>
      </Steps>

      <MoreList>
        <More title="Why use several models?">
          <p>
            Each one has different training data, a different architecture and a different
            &ldquo;thinking style&rdquo;. Merging their plans keeps the strengths of each and
            compensates for the individual weaknesses.
          </p>
        </More>
        <More title="How long does this take?">
          <p>
            About 1 to 2 hours, with agents doing most of the work on their own. You end up with a
            revised markdown plan that is ready to break into tasks, often 5,000 or more lines of
            detailed documentation.
          </p>
        </More>
      </MoreList>
    </Section>
  );
}

function BeadsPhase() {
  return (
    <Section id="phase-2" phase={2} title="Task breakdown (beads)">
      <Lead>
        This is the second half of planning. It turns one long plan into{" "}
        <Jargon term="beads">beads</Jargon>: granular tasks and epics with explicit dependencies,
        stored in JSONL or SQLite, that several agents can work through in parallel. Two real
        examples: the CASS project came to 347 beads, and SLB to 76 (14 epics and 62 tasks).
      </Lead>

      <Steps>
        <Step number={1} title="Create your project session">
          <p>This creates a session for your project with one Claude Code pane:</p>
          <CommandCard command="ntm spawn myproject --cc=1" />
        </Step>

        <Step number={2} title="Generate beads from your plan">
          <p>
            In Claude Code with {MODELS.claudeExecutor}, paste your final plan and use this prompt:
          </p>
          <Prompt label="Create beads" text={PROMPT_CREATE_BEADS} />
        </Step>

        <Step number={3} title="Review and refine the beads">
          <p>
            Once they exist, have Claude review them. You are still in &ldquo;plan space&rdquo;, so
            changes are cheap:
          </p>
          <Prompt label="Improve beads" text={PROMPT_REVIEW_BEADS} />
        </Step>

        <Step number={4} title="See what to work on first">
          <p>
            <Code>bv</Code> (in robot mode) and <Code>br</Code> show the graph and set priorities:
          </p>
          <CommandRows rows={TRIAGE_COMMANDS} />
        </Step>
      </Steps>

      <MoreList>
        <More title="What is in a bead?">
          <p>A bead is a to-do item that carries everything an agent needs to finish it:</p>
          <ul className="list-disc space-y-1 pl-5">
            <li>A clear task description with context</li>
            <li>Dependencies (what must be done first)</li>
            <li>Reasoning and rationale for the &ldquo;future self&rdquo;</li>
            <li>Status tracking (pending, in-progress, complete)</li>
          </ul>
          <p>
            BV computes metrics over them, such as PageRank (importance) and Critical Path
            (bottlenecks).
          </p>
        </More>
        <More title="Should beads refer back to the plan?">
          <p>
            No. Embed markdown snippets in the beads for context, but avoid pointing at the full
            plan once they are final. Each bead should be self-contained.
          </p>
        </More>
      </MoreList>
    </Section>
  );
}

function SwarmPhase() {
  return (
    <Section id="phase-3" phase={3} title="Implementation with a swarm">
      <Lead>
        You launch several Claude Code, Codex and Antigravity agents in parallel. Each works on
        different beads, and they coordinate through <Jargon term="agent-mail">Agent Mail</Jargon>.
        A real example: the CASS project produced about 11k lines of code in 5 hours, with 204
        commits and 151 tests passing.
      </Lead>

      <Steps>
        <Step number={1} title="Spawn the agents">
          <p>
            <Jargon term="ntm">NTM</Jargon> creates the terminal panes, each running a coding agent.
            This adds 7 agents to the Phase 2 session, which makes 8 in total (4 Claude Code, 2
            Codex, 2 Antigravity):
          </p>
          <CommandCard command="ntm add myproject --cc=3 --cod=2 --agy=2" />
          <p>
            To go further, run 3 or more machines with several subscriptions (for example 5 ChatGPT
            Pro, 5 Claude Max and 3 Google/Antigravity accounts).
          </p>
        </Step>

        <Step number={2} title="Give each agent its instructions">
          <p>Copy this prompt to every agent:</p>
          <Prompt label="New agent" text={PROMPT_AGENT_SWARM} />
        </Step>

        <Step number={3} title="Watch for “communication purgatory”">
          <p>
            Agents should be proactive about claiming and completing tasks. One that is stuck
            waiting should move to another available bead. The goal is continuous progress, not
            perfect coordination.
          </p>
        </Step>
      </Steps>

      <MoreList>
        <More title="How do agents stay out of each other's way?">
          <p>They make these calls themselves. You do not run them.</p>
          <dl className="divide-y divide-border">
            {COORDINATION_CALLS.map((call) => (
              <div key={call.name} className="py-2">
                <dt className="font-mono text-[0.8125rem] leading-6 text-foreground">
                  {call.name}
                </dt>
                <dd className="text-[0.9375rem]">{call.detail}</dd>
              </div>
            ))}
          </dl>
        </More>
        <More title="What stops a dangerous command?">
          <p>
            <Jargon term="dcg">DCG</Jargon> blocks destructive commands before they run. SLB handles
            the &ldquo;two-person rule&rdquo; for high-risk operations, such as deleting Kubernetes
            nodes: it needs a quorum of approvals from separate reviewer sessions, and Agent Mail
            carries the notifications.
          </p>
        </More>
        <More title="Which agent for which job?">
          <p>
            Claude for tasteful code quality, Codex for long autonomous runs with queued prompts,
            and Antigravity for reviews. Mix and match based on the type of task.
          </p>
        </More>
      </MoreList>
    </Section>
  );
}

function ReviewPhase() {
  return (
    <Section id="phase-4" phase={4} title="Review, testing and polish">
      <Lead>
        After the code is written, agents refine it on their own: reviews of their own work, peer
        reviews of other agents&apos; code, random inspections, UI/UX scrutiny, testing and
        documentation.
      </Lead>

      <Steps>
        <Step number={1} title="Review your own work with fresh eyes">
          <p>After any coding session, have the agent review itself:</p>
          <Prompt label="Fresh review" text={PROMPT_FRESH_REVIEW} />
        </Step>

        <Step number={2} title="Review each other's work">
          <p>Have agents review code written by their fellow agents:</p>
          <Prompt label="Check other agents" text={PROMPT_CHECK_OTHER_AGENTS} />
        </Step>

        <Step number={3} title="Scrutinize the interface">
          <p>Aim for the polish of a Stripe-level app:</p>
          <Prompt label="Scrutinize UI/UX" text={PROMPT_SCRUTINIZE_UI} />
        </Step>

        <Step number={4} title="Scan for bugs with UBS">
          <p>Run Ultimate Bug Scanner and fix every legitimate issue:</p>
          <Prompt label="Apply UBS" text={PROMPT_APPLY_UBS} />
        </Step>

        <Step number={5} title="Fill the gaps in the tests">
          <p>Check for full coverage, and turn what is missing into beads:</p>
          <Prompt label="Create tests" text={PROMPT_CREATE_TESTS} />
        </Step>
      </Steps>

      <MoreList>
        <More title="How do agents remember what they learned?">
          <p>
            With CM. Agents store and retrieve episodic sessions (through CASS), working-memory
            diaries, and procedural playbook rules. The pipeline is: generate context, reflect,
            curate the playbook, validate. That carries learning from one session to the next.
          </p>
        </More>
        <More title="When should I use /effort max?">
          <p>
            For deep reasoning on scrutinize_ui, check_orm and other high-stakes analysis prompts.
            These need the most a model can give.
          </p>
        </More>
      </MoreList>
    </Section>
  );
}

function ShipPhase() {
  return (
    <Section id="phase-5" phase={5} title="Deploy and maintain">
      <Lead>
        Use dedicated agents for git commits, deployment, and daily maintenance across all your
        projects.
      </Lead>

      <Steps>
        <Step number={1} title="Commit in logical groups">
          <p>Give this to one agent that does nothing else:</p>
          <Prompt label="Git commit" text={PROMPT_GIT_COMMIT} />
          <p>On a project with several agents, repeat it every 15 to 20 minutes.</p>
        </Step>

        <Step number={2} title="Run the full GitHub flow">
          <p>This covers the rest of the deployment:</p>
          <Prompt label="GitHub flow" text={PROMPT_DO_GH_FLOW} />
        </Step>

        <Step number={3} title="Leave the code to the agents">
          <p>
            Do not edit by hand after the agents. Let them handle git, so your edits do not cause
            conflicts. You can audit their work through exported mailboxes and bv&apos;s time-travel
            features.
          </p>
        </Step>
      </Steps>
    </Section>
  );
}

function DailyMaintenance() {
  return (
    <Section id="daily" title="Daily maintenance on autopilot">
      <div className="max-w-2xl space-y-4 leading-relaxed">
        <p>
          Make forward progress on{" "}
          <strong className="font-semibold text-foreground">every active project, every day</strong>
          , even when you&apos;re too busy to spend real mental bandwidth on all of them.
        </p>
        <p>
          The models are good enough now, and with comprehensive unit tests and e2e integration
          tests you don&apos;t need to worry about agents &ldquo;going rogue&rdquo;. If one of them
          makes a mistake, the other agents will probably catch it and fix it themselves.
        </p>
      </div>

      <Steps>
        <Step number={1} title="Start your machines">
          <p>
            Launch your VPS instances and open your agent terminals with NTM. To reconnect to a
            session:
          </p>
          <CommandCard command="ntm attach myproject" />
        </Step>
        <Step number={2} title="Send the autopilot prompts">
          <p>
            Use the command palette to send one of these to each agent. It is one button press per
            agent.
          </p>
          <PromptRows>
            {DAILY_PROMPTS.map((entry) => (
              <PromptRow key={entry.label} {...entry} />
            ))}
          </PromptRows>
        </Step>
        <Step number={3} title="Let the agents work">
          <p>
            Come back in three or more hours. In practice you can run these prompts on 8 or more
            projects a day and keep 3 machines busy the whole time.
          </p>
          <Note label="Test coverage is your safety net." caution>
            Autopilot only works safely when comprehensive unit tests and e2e integration tests are
            there as guardrails.
          </Note>
        </Step>
      </Steps>

      <MoreList>
        <More title="Which model for which prompt?">
          <dl className="space-y-4">
            <div>
              <dt className="font-medium text-foreground">
                {MODELS.claudeExecutor} at xhigh effort, or {MODELS.codexExecutor} at persistent
                effort (the ACFS <Code>cod</Code> default)
              </dt>
              <dd className="mt-1">
                For scrutinize_ui, check_orm and high-stakes analysis, which need deep reasoning.
              </dd>
            </div>
            <div>
              <dt className="font-medium text-foreground">
                {MODELS.claudeExecutor} or {MODELS.codexExecutor} at high effort
              </dt>
              <dd className="mt-1">
                For fresh_review, fix_bug, work_on_beads and routine coding. Fast and reliable.
              </dd>
            </div>
            <div>
              <dt className="font-medium text-foreground">Any capable model</dt>
              <dd className="mt-1">
                check_mail, reread_agents and git_commit work fine with any model.
              </dd>
            </div>
          </dl>
        </More>
      </MoreList>
    </Section>
  );
}

function QueuedPrompts() {
  return (
    <Section id="queue" title="Queued prompts in Codex">
      <Lead>
        Codex CLI lets you queue several messages, and runs them one after another. That is enough
        to set up a whole improvement cycle that runs on its own for hours. Enter these seven up
        front; each starts when the one before it completes.
      </Lead>

      <ol className="mt-7 divide-y divide-border border-y border-border">
        {QUEUE.map((step, i) => (
          <PromptRow key={step.label} number={i + 1} label={step.label} prompt={step.prompt} />
        ))}
      </ol>

      <div className="mt-7 space-y-5">
        <Note label="Codex only.">
          Claude Code interrupts the agent when you send a follow-up message, so queuing does not
          work there. Use individual prompts or the NTM palette instead.
        </Note>
        <Note label="Come back in three or more hours.">
          This works especially well with {MODELS.codexExecutor} at persistent effort in Codex (the
          ACFS <Code>cod</Code> default). You can run the cycle several times a day across all your
          projects.
        </Note>
        <Note label="Have the tests in place first." caution>
          Like autopilot, this only works safely with comprehensive tests acting as guardrails.
        </Note>
      </div>
    </Section>
  );
}

function PromptLibrary() {
  return (
    <Section id="prompt-library" title="Prompt library">
      <Lead>
        Every prompt on this page, and the rest that I use. Set them up once in NTM&apos;s command
        palette and each takes a single button press to send.
      </Lead>

      <div className="mt-7 divide-y divide-border border-y border-border">
        {PROMPT_LIBRARY.map((group) => (
          <details key={group.title} className="group">
            <DisclosureSummary>
              <span className="block text-foreground">
                {group.title}{" "}
                <span className="font-mono text-sm font-normal text-muted-foreground">
                  {group.prompts.length}
                </span>
              </span>
              <span className="block text-sm font-normal leading-relaxed text-muted-foreground">
                {group.prompts.map((prompt) => prompt.label).join(", ")}
              </span>
            </DisclosureSummary>
            <ul className="mb-4 divide-y divide-border border-t border-border">
              {group.prompts.map((prompt) => (
                <PromptRow
                  key={prompt.key}
                  label={prompt.label}
                  desc={prompt.desc}
                  prompt={prompt.prompt}
                  commandKey={prompt.key}
                />
              ))}
            </ul>
          </details>
        ))}
      </div>

      <SubHeading>Set up the command palette</SubHeading>
      <p className="mt-2 max-w-2xl leading-relaxed">
        Add your prompts to <Code>~/.config/ntm/command_palette.md</Code>, then run{" "}
        <Code>ntm bind</Code> to open the palette with F6. Pick a prompt, then press a number key to
        choose which agents receive it.
      </p>
      <div className="mt-5">
        <Note label="A keypad helps.">
          A small programmable keypad (about $60 on Temu) can send any prompt with a single button.
          Keep one next to each of your machines.
        </Note>
      </div>
    </Section>
  );
}

function ProjectStack() {
  return (
    <Section id="stack" title="Recommended project stack">
      <Lead>
        For a new project with an agent swarm, this is the stack I recommend. All of it is modern
        and type-safe, which suits AI coding agents.
      </Lead>
      <Facts rows={TECH_STACK} />
      <MoreList>
        <More title="Why this stack?">
          <p>
            These tools have excellent TypeScript support, which coding agents use to generate
            better code. Type inference means fewer errors and more reliable autonomous work.
          </p>
          <p>
            TanStack and Drizzle ORM both have strong typing that helps agents understand your data
            structures. Framer Motion has declarative APIs that agents can reason about easily. The
            Vercel AI SDK has streaming and tool calling built in.
          </p>
        </More>
      </MoreList>
    </Section>
  );
}

// ============================================================
// PAGE
// ============================================================

export default function WorkflowPage() {
  return (
    <div className="min-h-screen bg-background text-foreground">
      <SiteHeader themeable />
      <main id="main-content" tabIndex={-1} className="mx-auto max-w-6xl px-5 pb-14 sm:px-8 sm:pb-24">
        <PageIntro title="The agentic workflow">
          <p>
            Part Two of setup: what to do once your server is ready, from the first idea to a
            project that agents maintain every day.
          </p>
          <p className="mt-2 text-base">
            <Link
              href="/wizard/launch-onboarding"
              className={cn(inlineLink, "inline-flex min-h-11 items-center")}
            >
              Back to Part One
            </Link>
          </p>
        </PageIntro>

        <ContentsDisclosure />

        <div className="gap-x-16 max-lg:pt-10 lg:grid lg:grid-cols-[13rem_minmax(0,1fr)] lg:border-t lg:border-border lg:pt-12">
          <ContentsColumn />
          <div className="min-w-0">
            <ShortVersion />
            <BeforeYouStart />
            <PlanPhase />
            <BeadsPhase />
            <SwarmPhase />
            <ReviewPhase />
            <ShipPhase />
            <DailyMaintenance />
            <QueuedPrompts />
            <PromptLibrary />
            <ProjectStack />

            <div className="leading-relaxed text-muted-foreground">
              <p className="max-w-2xl">
                Not set up yet? Start with the wizard, or pick up Part One where you left it.
              </p>
              <p className="mt-2 flex flex-wrap gap-x-7">
                <Link
                  href="/wizard/os-selection"
                  className={cn(inlineLink, "inline-flex min-h-11 items-center")}
                >
                  Start the wizard
                </Link>
                <Link
                  href="/wizard/launch-onboarding"
                  className={cn(inlineLink, "inline-flex min-h-11 items-center")}
                >
                  Back to Part One
                </Link>
              </p>
            </div>
          </div>
        </div>
      </main>
      <SiteFooter />
    </div>
  );
}
